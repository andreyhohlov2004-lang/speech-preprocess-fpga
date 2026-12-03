# Предобработка речи на ПЛИС

Блок на SystemVerilog принимает монофонические отсчёты PCM16 с частотой 16 кГц и выдаёт 40 спектральных признаков на кадр. Верхний модуль проекта — `speech_preprocess_avalon`. Через его регистры можно загрузить отсчёты во входную RAM, настроить обработку, запустить её и прочитать результат из FIFO.

| Что посмотреть | Где открыть |
| --- | --- |
| Верхний модуль и подключения регистров | [speech_preprocess_avalon.sv](lab1/speech_preprocess/speech_preprocess_avalon.sv) |
| Соединение вычислительных блоков | [speech_preprocess.sv](lab1/speech_preprocess/speech_preprocess.sv) |
| Проект Quartus II | [speech_preprocess_avalon.qpf](lab1/speech_preprocess/speech_preprocess_avalon.qpf) |
| Карта 44 регистров, включая входную RAM и выходной FIFO | [PDF для просмотра](docs/speech_registers.pdf) · [Word](lab2/speech_registers.docx) · [описание SystemRDL](lab2/speech_registers.rdl) · [исходная таблица Excel](docs/register_space_speech_preprocessing.xlsx) |
| Математическая модель | [speech_fixed.py](lab1/speech_preprocess/python/speech_fixed.py) |
| Проверка через Avalon-MM | [Тестбенч](lab1/speech_preprocess/tests/tb_speech_registers.sv) · [эталонные значения](lab1/speech_preprocess/tests/default_features.mem) |

## Как проходит кадр

```mermaid
flowchart LR
    RAM[Входная RAM] --> FIR[КИХ-фильтр] --> BUF[Кольцевой буфер]
    BUF --> WIN[Окно] --> FFT[БПФ] --> PWR[Спектр мощности]
    PWR --> MEL[Mel-фильтры] --> LOG[Логарифм] --> NORM[Нормирование] --> FIFO[Выходной FIFO]
```

В исходном режиме окно Хэмминга охватывает 400 отсчётов (25 мс). Следующий кадр начинается через 160 отсчётов (10 мс). Для БПФ кадр дополняется нулями до 512 точек. [Описание блоков и режимов](lab1/speech_preprocess/README.md)

## Как проверить

1. **Python.** Из корня репозитория запустить `python lab1/speech_preprocess/python/speech_fixed.py`. Модель использует стандартную библиотеку Python 3 и печатает индекс и значение каждого признака в десятичном и шестнадцатеричном виде.
2. **ModelSim.** Открыть папку `lab1/speech_preprocess` как рабочую директорию. В окне Transcript выполнить `do tests/run_registers_modelsim.do`. Тест загружает отсчёты по Avalon-MM, читает FIFO и сравнивает содержимое с эталоном. Для вычислительного ядра предусмотрен отдельный тест `do tests/run_modelsim.do`.
3. **Quartus II.** Открыть `lab1/speech_preprocess/speech_preprocess_avalon.qpf`. Проект проверен в Quartus II 9.1 SP2 для Stratix II EP2S15F484C3. [Сводка размещения](docs/quartus-fit.txt)

На контрольном кадре все 40 значений, прочитанных в ModelSim через регистры, совпали с эталоном. Для дальнейшего подключения к Nios II подготовлен [компонент Qsys](lab1/speech_preprocess/speech_preprocess_avalon_hw.tcl).

## Документация и генерация регистров

Для просмотра интерактивного справочника скачать репозиторий через **Code → Download ZIP**, распаковать и открыть `lab2/output/speech_preprocess/index.html`. PDF в таблице выше можно открыть прямо на GitHub.

Для повторной генерации после изменения `lab2/speech_registers.rdl` выполнить из корня репозитория:

```console
python -m pip install -r lab2/requirements.txt
python lab2/generate_speech_registers.py
```

Генератор обновляет SystemVerilog, HTML и документ Word. PDF в папке `docs` — снимок документа на момент публикации.
