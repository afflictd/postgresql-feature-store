from importlib import import_module
from pathlib import Path

import altair as alt
import pandas as pd
import streamlit as st

score = import_module("ML-pipeline.predict").score

TEAL = "#20b8a6"
GOLD = "#eea840"
LABELS = {
    "orders_30d": "Заказы за 30 дней",
    "spend_30d": "Сумма покупок за 30 дней",
    "items_30d": "Единицы товара за 30 дней",
    "days_since_last_purchase": "Дней с последней покупки",
    "customer_age_days": "Дней с первой покупки",
    "avg_order_value_90d": "Средний чек за 90 дней",
}


def label(key):
    return f"{LABELS[key]} · {key}" if key in LABELS else key


def cards(values):
    for column, (title, value) in zip(st.columns(len(values)), values.items()):
        column.metric(title, value, border=True)


def vector(values):
    st.dataframe(
        pd.DataFrame(
            [
                {"Признак": label(k), "Значение": "—" if v is None else str(v)}
                for k, v in values.items()
            ]
        ),
        hide_index=True,
        width="stretch",
    )


def trend(points, title, cutoff=None, chosen=None):
    frame = pd.DataFrame(points, columns=["day", "value"])
    frame["day"] = pd.to_datetime(frame.day)
    frame["date_label"] = frame.day.dt.strftime("%d.%m.%Y")
    if cutoff:
        frame["future"] = frame.day > pd.Timestamp(cutoff)
    base = alt.Chart(frame).encode(
        x=alt.X(
            "day:T",
            title=None,
            axis=alt.Axis(format="%d.%m", values=frame.day.tolist(), labelAngle=0),
        ),
        y=alt.Y("value:Q", title=title),
        tooltip=[
            alt.Tooltip("date_label:N", title="Срез"),
            alt.Tooltip("value:Q", title=title),
        ],
    )
    line = base.mark_line(color=TEAL, strokeWidth=2)
    dots = base.mark_circle(size=90, color=TEAL)
    layers = [line, dots]
    if cutoff:
        layers[1] = dots.encode(
            color=alt.condition(alt.datum.future, alt.value("#9a9da5"), alt.value(TEAL))
        )
        marker = alt.Chart(pd.DataFrame({"day": [pd.Timestamp(cutoff)]}))
        layers.append(marker.mark_rule(color=GOLD, strokeDash=[5, 4]).encode(x="day:T"))
        if chosen:
            layers.append(
                base.transform_filter(
                    alt.datum.date_label == chosen.strftime("%d.%m.%Y")
                ).mark_point(size=240, color=GOLD, strokeWidth=3)
            )
    st.altair_chart(alt.layer(*layers).properties(height=260), width="stretch")


def experiments(bundle):
    st.subheader("Итоговая модель · тест за ноябрь 2011")
    metrics = bundle["test_metrics"]
    cards(
        {
            k: f"{metrics[k]:.4f}"
            for k in ["ROC-AUC", "Average Precision", "Precision", "Recall", "F1"]
        }
    )
    st.caption(
        f"HistGradientBoosting · порог {bundle['threshold']:.4f} · доля повторных покупок {metrics['Positive rate']:.1%}"
    )
    st.subheader("Выбор модели · валидация за октябрь 2011")
    st.caption(
        "Сохранённые результаты экспериментов на 5 438 наблюдениях. Обучение — май–сентябрь."
    )
    df = pd.read_csv(
        Path(__file__).resolve().with_name("validation.tsv"), sep="\t"
    )
    choice = st.radio(
        "Сравнить", ["Модели и пороги", "Состав признаков"], horizontal=True
    )
    data = df[
        df.experiment == ("models" if choice == "Модели и пороги" else "features")
    ].drop(columns="experiment")
    data.columns = ["Модель", "Порог", "ROC-AUC", "AP", "Precision", "Recall", "F1"]
    st.dataframe(
        data,
        hide_index=True,
        width="stretch",
        column_config={
            k: st.column_config.NumberColumn(format="%.4f") for k in data.columns[1:]
        },
    )
    if choice == "Модели и пороги":
        st.write(
            "Для бустинга снижение порога с 0,5 до 0,1956 подняло Recall с 0,2369 до 0,6919. Precision снизилась с 0,5029 до 0,3584."
        )
    else:
        st.write(
            "Добавление среднего чека за 90 дней повысило F1 с 0,2697 до 0,2771. Оба эксперимента используют общую выборку v2."
        )


def inference(bundle, customer, row, latest):
    st.subheader(f"Повторная покупка за 30 дней · клиент {customer}")
    st.caption(
        f"Модель использует только {bundle['feature_set']} v{bundle['version']}. Дата из истории на прогноз не влияет."
    )
    if latest is None or not row or row[0] != latest:
        st.warning("Для клиента нет вектора на дату последнего среза модели.")
        return
    try:
        probability, decision = score(bundle, row, latest)
    except ValueError as exc:
        st.error(str(exc))
        return
    left, right = st.columns([1, 2])
    with left, st.container(border=True):
        st.metric("Вероятность покупки", f"{probability:.2%}")
        st.progress(probability)
        st.subheader("Ожидается покупка" if decision else "Ниже порога покупки")
        st.caption(f"Срез {latest:%d.%m.%Y} · порог {bundle['threshold']:.2%}")
    with right:
        vector({key: row[1][key] for key in bundle["features"]})
    st.caption(
        "Прогноз на дату последнего среза. Для декабря в исходных данных нет полных 30 дней наблюдения."
    )
