import tomllib
from datetime import date
from importlib import import_module

import joblib
import pandas as pd
import psycopg
import streamlit as st
from Visualization.panels import (
    LABELS,
    cards,
    experiments,
    inference,
    label,
    trend,
    vector,
)
from Visualization.performance import performance

CONFIG = import_module("ML-pipeline.dataset").CONFIG

st.set_page_config(page_title="Feature Store · Online Retail II", layout="wide")
config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
bundle = joblib.load(CONFIG.parents[1] / config["output"]["model"])
name, version = bundle["feature_set"], bundle["version"]
st.caption("POSTGRESQL    /    ONLINE RETAIL II")
st.title("Хранилище признаков")
overview, registry, explorer, ml, prediction, benchmark = st.tabs(
    [
        "Обзор системы",
        "Реестр признаков",
        "История и срезы",
        "ML-эксперименты",
        "Прогноз",
        "Производительность",
    ]
)
with ml:
    experiments(bundle)
with benchmark:
    performance()

with st.sidebar:
    st.header("Параметры")
    db = {**config["database"], "user": config["dashboard"]["user"]}
    with st.expander(
        "Подключение PostgreSQL", expanded=not st.session_state.get("connected", False)
    ):
        st.caption(f"{db['dbname']} · {db['user']} · только чтение")
        password = st.text_input("Пароль PostgreSQL", type="password")
    st.button("Обновить данные")
if not password:
    for tab in (overview, registry, explorer, prediction):
        tab.info(
            "Введите пароль PostgreSQL в боковой панели. ML-эксперименты доступны без подключения."
        )
    st.stop()

try:
    with psycopg.connect(**db, password=password, connect_timeout=5) as conn:
        conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
        st.session_state.connected = True
        totals = conn.execute("""
            SELECT (SELECT count(*) FROM fs.feature_sets),
                   (SELECT count(*) FROM fs.feature_versions),
                   (SELECT count(*) FROM fs.features),
                   (SELECT count(*) FROM fs.materializations),
                   (SELECT count(*) FROM fs.feature_history)
        """).fetchone()
        catalog = conn.execute("""
            SELECT s.name,v.version,v.version_id,s.entity,s.description,v.function_definition
            FROM fs.feature_sets s JOIN fs.feature_versions v USING(set_id)
            ORDER BY s.name,v.version DESC
        """).fetchall()
        if not catalog:
            st.warning("Нет зарегистрированных версий.")
            st.stop()
        with st.sidebar:
            sets = list(dict.fromkeys(r[0] for r in catalog))
            selected = st.selectbox(
                "Набор признаков", sets, index=sets.index(name) if name in sets else 0
            )
            versions = [r[1] for r in catalog if r[0] == selected]
            current = st.selectbox(
                "Версия для обзора и истории", versions, format_func=lambda n: f"v{n}"
            )
            _, _, vid, entity, description, definition = next(
                r for r in catalog if r[:2] == (selected, current)
            )
            ids = [
                r[0]
                for r in conn.execute(
                    "SELECT DISTINCT entity_id FROM fs.feature_history WHERE version_id=%s ORDER BY entity_id",
                    (vid,),
                ).fetchall()
            ]
            customer = st.selectbox(
                "Поиск по ID",
                ids,
                index=ids.index("12748.0") if "12748.0" in ids else 0 if ids else None,
            )
            st.caption(f"Прогноз использует {name} v{version}.")
        fields = conn.execute(
            "SELECT name,data_type,description FROM fs.features WHERE version_id=%s ORDER BY feature_id",
            (vid,),
        ).fetchall()
        snapshots = conn.execute(
            "SELECT feature_date,row_count FROM fs.materializations WHERE version_id=%s ORDER BY feature_date",
            (vid,),
        ).fetchall()
        history = conn.execute(
            "SELECT feature_date,features FROM fs.feature_history WHERE version_id=%s AND entity_id=%s ORDER BY feature_date",
            (vid, customer),
        ).fetchall()
        with explorer:
            st.subheader(f"{selected} v{current} · ID {customer}")
            left, right = st.columns(2)
            feature = left.selectbox(
                "Признак в динамике", [f[0] for f in fields], format_func=label
            )
            cutoff = right.date_input(
                "Дата прогноза", date(2011, 11, 20), format="DD.MM.YYYY"
            )
        match = conn.execute(
            "SELECT feature_date,features FROM fs.get_historical_features(%s,%s,%s,%s)",
            (selected, current, customer, cutoff),
        ).fetchone()
        latest = conn.execute(
            """SELECT max(feature_date) FROM fs.materializations
            JOIN fs.feature_versions USING(version_id) JOIN fs.feature_sets USING(set_id)
            WHERE name=%s AND version=%s""",
            (name, version),
        ).fetchone()[0]
        row = conn.execute(
            "SELECT feature_date,features FROM fs.get_online_features(%s,%s,%s)",
            (name, version, customer),
        ).fetchone()
except psycopg.Error as error:
    st.session_state.connected = False
    st.error(
        f"Проверьте подключение и схему fs. Код PostgreSQL: {error.sqlstate or 'нет соединения'}"
    )
    st.stop()

with overview:
    st.subheader("Все наборы и версии")
    cards(
        dict(
            zip(
                [
                    "Наборы",
                    "Версии",
                    "Признаки в версиях",
                    "Срезы",
                    "Векторы в истории",
                ],
                [f"{n:,}".replace(",", " ") for n in totals],
            )
        )
    )
    st.caption("Один и тот же признак учитывается отдельно в каждой версии.")
    st.subheader(f"{selected} v{current} · размер срезов")
    if snapshots:
        trend(snapshots, "Число векторов")
    st.subheader("Как данные попадают в модель")
    st.markdown("Исходные покупки → SQL-функция версии → материализация в PostgreSQL")
    a, b = st.columns(2)
    a.info(
        "**Offline · обучение**\n\nИстория → срез на дату наблюдения → обучающая выборка"
    )
    b.success(
        "**Online · прогноз**\n\nАктуальные значения → шесть признаков v2 → вероятность покупки"
    )

with registry:
    st.subheader(f"{selected} v{current} · {entity}")
    st.caption(description or "")
    st.dataframe(
        pd.DataFrame(
            [(LABELS.get(k, k), k, t, d) for k, t, d in fields],
            columns=["Признак", "Имя в SQL", "Тип", "Описание из реестра"],
        ),
        hide_index=True,
        width="stretch",
    )
    with st.expander("SQL при регистрации версии"):
        st.code(definition, language="sql")

with explorer:
    if history and feature:
        chosen = match[0] if match else None
        points = [(d, x.get(feature)) for d, x in history]
        if any(isinstance(x, (int, float)) for _, x in points):
            trend(points, LABELS.get(feature, feature), cutoff, chosen)
            st.caption(
                "Пунктир — дата прогноза. Кольцо — выбранный срез. Серые точки — будущие значения."
            )
        if match:
            future = next((d for d, _ in history if d > cutoff), None)
            reason = f"На {cutoff:%d.%m.%Y} доступен срез от {chosen:%d.%m.%Y}."
            if future:
                reason += f" Следующий срез от {future:%d.%m.%Y} ещё недоступен."
            st.success(reason)
            vector(match[1])
        else:
            st.info("До выбранной даты включительно нет доступных срезов.")
        with st.expander("История всех признаков"):
            st.dataframe(
                pd.DataFrame(
                    [
                        {"Дата": d.strftime("%d.%m.%Y"), **x}
                        for d, x in reversed(history)
                    ]
                ),
                hide_index=True,
            )
    else:
        st.info("Нет истории для выбранной версии.")

with prediction:
    if selected == name and customer:
        inference(bundle, customer, row, latest)
    else:
        st.info(f"Для прогноза выберите набор {name} и клиента.")
