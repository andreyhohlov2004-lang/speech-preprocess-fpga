"""Render the SystemRDL register map into a Word reference."""

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor


GROUPS = (
    ('Управление и прерывания', 0x00, 0x10),
    ('Параметры кадра и диагностика', 0x14, 0x44),
    ('Оконная обработка и БПФ', 0x48, 0x5C),
    ('Mel и нормирование', 0x60, 0x70),
    ('Результат и отладка', 0x74, 0x8C),
    ('Входная память и очередь результатов', 0x90, 0xAC),
)


def access(field):
    software = field.get_property('sw').name
    if field.get_property('singlepulse'):
        return 'Pulse'
    onwrite = field.get_property('onwrite')
    if onwrite and onwrite.name == 'woclr':
        return 'W1C'
    return {'r': 'R', 'w': 'W', 'rw': 'R/W'}[software]


def element(name, **attrs):
    node = OxmlElement(f'w:{name}')
    for key, value in attrs.items():
        node.set(qn(f'w:{key}'), str(value))
    return node


def table(document, headings, widths, rows, group_start=None):
    item = document.add_table(rows=1, cols=len(headings))
    item.alignment = WD_TABLE_ALIGNMENT.CENTER
    item.autofit = False
    properties = item._tbl.tblPr
    borders = element('tblBorders')
    for side in ('top', 'left', 'bottom', 'right', 'insideH', 'insideV'):
        borders.append(element(side, val='single', sz=4, color='D6DDE5'))
    properties.append(borders)
    padding = element('tblCellMar')
    for side, width in [('top', 28), ('bottom', 28), ('left', 82), ('right', 82)]:
        padding.append(element(side, w=width, type='dxa'))
    properties.append(padding)

    for column, width in zip(item.columns, widths):
        column.width = Cm(width)

    def fill_row(row, values, heading=False, first_in_group=False):
        settings = row._tr.get_or_add_trPr()
        settings.append(element('cantSplit'))
        if heading:
            settings.append(element('tblHeader'))
        for index, (cell, width, value) in enumerate(zip(row.cells, widths, values)):
            cell.width = Cm(width)
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
            if heading:
                cell._tc.get_or_add_tcPr().append(element('shd', fill='E7EDF3'))
            paragraph = cell.paragraphs[0]
            paragraph.paragraph_format.space_after = Pt(0)
            paragraph.paragraph_format.space_before = Pt(0)
            paragraph.paragraph_format.line_spacing = 1.04
            if index == 0:
                paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
            run = paragraph.add_run(str(value))
            run.font.size = Pt(9.2)
            run.bold = heading or (first_in_group and index in (0, 1))
            run.font.color.rgb = RGBColor.from_string('111827')

    fill_row(item.rows[0], headings, heading=True)
    for index, values in enumerate(rows):
        previous = group_start is not None and group_start[index]
        fill_row(item.add_row(), values, first_in_group=previous)
    return item


def write_document(root, output_path):
    document = Document()
    section = document.sections[0]
    section.page_width = Cm(21)
    section.page_height = Cm(29.7)
    section.top_margin = Cm(1.65)
    section.bottom_margin = Cm(1.65)
    section.left_margin = Cm(1.65)
    section.right_margin = Cm(1.65)

    for style_name in ('Normal', 'Title', 'Heading 1', 'Heading 2', 'List Number'):
        style = document.styles[style_name]
        style.font.name = 'Calibri'
        style.font.color.rgb = RGBColor.from_string('000000')
    document.styles['Normal'].font.size = Pt(11)
    document.styles['Normal'].paragraph_format.space_after = Pt(6)
    document.styles['Title'].font.size = Pt(25)
    document.styles['Heading 1'].font.size = Pt(17)
    document.styles['Heading 2'].font.size = Pt(13)
    document.core_properties.title = 'Карта регистров предобработки речи'
    document.core_properties.subject = 'Интерфейс Avalon-MM и доступ к памяти'

    footer = section.footer.paragraphs[0]
    footer.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    footer.add_run('Карта регистров  ·  ').font.size = Pt(9)
    footer._p.append(element('fldSimple', instr='PAGE'))

    document.add_paragraph('Карта регистров предобработки речи', 'Title')
    document.add_paragraph('Карта применяется к верхнему модулю speech_preprocess_avalon. '
                           'Регистры управляют входной RAM, вычислительным трактом и выходным FIFO. '
                           'Все смещения в документе даны в байтах относительно базы. '
                           'На вход Avalon-MM avs_address подаётся смещение, делённое на четыре.')
    document.add_heading('Порядок обработки одного кадра', level=2)
    for step in (
        'Запиши 0 в INPUT_ADDR (0x90) и INPUT_BASE (0x98), длину порции в INPUT_LENGTH (0x9C).',
        'Установи INPUT_CMD = 2 и запиши отсчёты PCM16 через INPUT_DATA (0x94). Адрес будет увеличиваться автоматически.',
        'Запиши INPUT_CMD = 3 для подачи порции и CONTROL = 3 для запуска одного кадра. Для непрерывного режима используй CONTROL = 9.',
        'Дождись STATUS.RESULT_VALID. Прочитай RESULT_LENGTH и по очереди задай индексы в RESULT_ADDR для чтения RESULT_DATA.',
        'Запиши 1 в RESULT_RELEASE после чтения всего вектора. FIFO откроет следующий готовый вектор.',
    ):
        document.add_paragraph(step, 'List Number')

    document.add_heading('Диапазоны адресов', level=2)
    table(document, ('Смещение', 'Назначение'), (3.2, 14.5),
          [(f'0x{first:02X}–0x{last:02X}', title) for title, first, last in GROUPS])
    document.add_paragraph('R — чтение, W — запись, R/W — чтение и запись. '
                           'W1C очищает флаг при записи единицы. Pulse формирует импульс на один такт. '
                           'В графе сброса «—» означает, что значение поступает напрямую от блока памяти.')

    registers = list(root.top.registers())
    for title, first, last in GROUPS:
        document.add_page_break()
        document.add_heading(title, level=1)
        rows = []
        starts = []
        for register in registers:
            if not first <= register.absolute_address <= last:
                continue
            fields = list(register.fields())
            for index, field in enumerate(fields):
                reset = field.get_property('reset')
                bits = str(field.low) if field.low == field.high else f'{field.high}:{field.low}'
                reset_text = '—' if reset is None else (f'0x{reset:X}' if field.width > 1 else str(reset))
                rows.append((f'0x{register.absolute_address:02X}' if not index else '',
                             register.inst_name if not index else '', field.inst_name.upper(),
                             bits, f'{access(field)} / {reset_text}', field.get_property('desc') or ''))
                starts.append(index == 0)
        table(document, ('Адрес', 'Регистр', 'Поле', 'Биты', 'Доступ / сброс', 'Назначение'),
              (1.33, 3.05, 3.38, 0.94, 2.15, 6.85), rows, starts)

    document.save(output_path)
