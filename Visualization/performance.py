import math
import tomllib
from pathlib import Path

import pandas as pd
import streamlit as st
from Visualization.panels import GOLD, TEAL, cards


def number(value, digits=2):
    return f"{value:,.{digits}f}".replace(",", " ").replace(".", ",")


def performance():
    path = Path(__file__).resolve().with_name("benchmark.toml")
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    direct, batch, cost = data["direct"][0], data["batch"][0], data["backfill_ms"]
    threshold = math.ceil(cost / (direct - batch))
    st.subheader("Сколько времени экономит повторное использование признаков")
    st.caption(
        "Замеры PostgreSQL · customer_features v2 · май–ноябрь 2011 · 36 285 строк. Фильтры боковой панели не меняют результаты."
    )
    cards(
        {
            "Ускорение сборки": number(direct / batch) + "×",
            "Расчёт 7 срезов": number(cost / 1000, 3) + " с",
            "Окупаемость по времени": f"Сборка № {threshold}",
        }
    )
    n = st.slider("Сколько раз собираем одну и ту же выборку?", 1, 20, 2)
    elapsed = pd.DataFrame(
        {
            "Прямой расчёт": [i * direct / 1000 for i in range(n + 1)],
            "С материализацией": [(cost + i * batch) / 1000 for i in range(n + 1)],
        }
    )
    delta = elapsed.iloc[-1, 0] - elapsed.iloc[-1, 1]
    plot, info = st.columns([2, 1])
    with plot:
        st.line_chart(
            elapsed,
            color=[GOLD, TEAL],
            x_label="Число сборок",
            y_label="Суммарное время, с",
            height=250,
        )
    with info:
        st.metric(
            "Экономия времени" if delta >= 0 else "Дополнительное время",
            number(abs(delta), 3) + " с",
        )
        for key, value in elapsed.iloc[-1].items():
            st.write(f"{key} · {number(value, 3)} с")
    st.caption(
        "Оценка по медианам и одному замеру Backfill. Срезы рассчитываются один раз. Подготовка меток, сеть и обучение исключены."
    )
    st.subheader("Серверное время после прогрева")
    rows = {
        "Расчёт для клиента": "calculate",
        "Из истории": "history",
        "Из Online Store": "online",
        "Выборка · пересчёт": "direct",
        "Выборка · из истории": "batch",
    }
    st.dataframe(
        pd.DataFrame(
            [
                [
                    title,
                    6 if key in ("direct", "batch") else 15,
                    *[number(x, 3) for x in data[key]],
                ]
                for title, key in rows.items()
            ],
            columns=["Запрос", "Повторы", "Медиана, мс", "Мин., мс", "Макс., мс"],
        ),
        hide_index=True,
        width="stretch",
    )
    st.caption(
        "Первые три строки — клиент 12748.0 на 01.12.2011. Последние две — сборка всей выборки. Результаты запросов совпали."
    )
    st.subheader("Объём хранения")
    sizes = data["allocated"]
    st.write(
        f"Три таблицы с индексами по всем версиям занимают {number(sum(sizes.values()) / 2**20)} МиБ."
    )
    cards({k: number(v / 2**20, 3) + " МиБ" for k, v in sizes.items()})
    st.caption(
        f"Отдельная оценка для семи срезов v2 — {number(data['payload_bytes'] / 2**20)} МиБ только для JSONB. Этот объём не прибавляется к размеру таблиц."
    )
