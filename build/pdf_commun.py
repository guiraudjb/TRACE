"""
Infrastructure PDF commune aux générateurs de documentation mobiTrace
(même charte graphique que generate_bom_pdf.py : bleu Marianne, police DejaVu
Unicode, bandeaux d'en-tête/pied). Importée par les generate_*_pdf.py.

Chaque script générateur reste l'unique source de vérité de SON document : le
PDF correspondant de var/www/html/TRACE/Documentation/ est régénéré à chaque
exécution.
"""
from pathlib import Path
from fpdf import FPDF
from fpdf.fonts import FontFace
from fpdf.enums import XPos, YPos
from datetime import date

FONT_DIR = "/usr/share/fonts/truetype/dejavu/"

BLUE_DARK = (0, 0, 145)
BLUE_MED = (0, 91, 187)
BLUE_LIGHT = (224, 232, 255)
GREY_DARK = (66, 70, 82)
GREEN_OK = (24, 128, 56)
GREEN_BG = (226, 245, 230)
ORANGE_WARN = (200, 110, 10)
ORANGE_BG = (255, 238, 214)
RED_CRIT = (168, 30, 30)
RED_BG = (250, 224, 221)
GREY_LIGHT = (246, 246, 246)
GREY_BORDER = (204, 204, 204)
GREY_TEXT = (110, 110, 110)
BLACK = (0, 0, 0)
WHITE = (255, 255, 255)

MARGIN_L = 16
MARGIN_R = 16
PAGE_W = 210
CONTENT_W = PAGE_W - MARGIN_L - MARGIN_R

TODAY = date.today().strftime("%d/%m/%Y")


class PDF(FPDF):
    def __init__(self, footer_label, header_label="mobiTrace — Document confidentiel interne"):
        super().__init__(orientation="P", unit="mm", format="A4")
        self.footer_label = footer_label
        self.header_label = header_label
        self.set_margins(MARGIN_L, 22, MARGIN_R)
        self.set_auto_page_break(auto=True, margin=18)
        self.add_font("Sans", "", FONT_DIR + "DejaVuSans.ttf")
        self.add_font("Sans", "B", FONT_DIR + "DejaVuSans-Bold.ttf")
        self.add_font("Sans", "I", FONT_DIR + "DejaVuSans-Oblique.ttf")
        self.add_font("Sans", "BI", FONT_DIR + "DejaVuSans-BoldOblique.ttf")
        self.add_font("Mono", "", FONT_DIR + "DejaVuSansMono.ttf")
        self.add_font("Mono", "B", FONT_DIR + "DejaVuSansMono-Bold.ttf")

    def header(self):
        self.set_fill_color(*BLUE_DARK)
        self.rect(0, 0, PAGE_W, 13, "F")
        self.set_y(2)
        self.set_font("Sans", "B", 8.5)
        self.set_text_color(*WHITE)
        self.cell(0, 9, self.header_label, align="C")
        self.set_text_color(*BLACK)
        self.set_y(20)

    def footer(self):
        self.set_y(-13)
        self.set_fill_color(*BLUE_DARK)
        self.rect(0, self.get_y(), PAGE_W, 14, "F")
        self.set_font("Sans", "I", 7.5)
        self.set_text_color(*WHITE)
        self.cell(0, 13, f"{self.footer_label}  |  Édité le {TODAY}  |  Page {self.page_no()}", align="C")
        self.set_text_color(*BLACK)

    def h1(self, text):
        self.ln(4)
        self.set_fill_color(*BLUE_DARK)
        self.set_text_color(*WHITE)
        self.set_font("Sans", "B", 12.5)
        self.cell(CONTENT_W, 9, f"  {text}", fill=True, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_text_color(*BLACK)
        self.ln(2)

    def h2(self, text):
        self.ln(3)
        self.set_fill_color(*BLUE_LIGHT)
        self.set_text_color(*BLUE_DARK)
        self.set_font("Sans", "B", 10.5)
        self.set_draw_color(*BLUE_MED)
        self.set_line_width(0.4)
        self.cell(CONTENT_W, 7.5, f"  {text}", border="L", fill=True, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_text_color(*BLACK)
        self.set_draw_color(*BLACK)
        self.ln(1)

    def h3(self, text):
        self.ln(2)
        self.set_font("Sans", "B", 9.5)
        self.set_text_color(*BLUE_MED)
        self.cell(CONTENT_W, 6, text, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_text_color(*BLACK)

    def body(self, text, size=9):
        self.set_font("Sans", "", size)
        self.multi_cell(CONTENT_W, 5.2, text, new_x=XPos.LMARGIN, new_y=YPos.NEXT)

    def bullet(self, text, level=1, bold_prefix=None):
        indent = 4 * level
        self.set_x(MARGIN_L + indent)
        self.set_font("Sans", "", 8.8)
        prefix_char = "•" if level == 1 else "–"
        if bold_prefix:
            self.set_font("Sans", "B", 8.8)
            bw = self.get_string_width(bold_prefix) + 1
            self.cell(bw, 5.2, bold_prefix, new_x=XPos.RIGHT, new_y=YPos.LAST)
            self.set_font("Sans", "", 8.8)
            self.multi_cell(CONTENT_W - indent - bw, 5.2, text, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        else:
            self.multi_cell(CONTENT_W - indent, 5.2, f"{prefix_char}  {text}", new_x=XPos.LMARGIN, new_y=YPos.NEXT)

    def note(self, text, color=GREY_LIGHT, border_color=None):
        self.ln(1)
        self.set_fill_color(*color)
        self.set_draw_color(*(border_color or GREY_BORDER))
        self.set_line_width(0.3)
        self.set_font("Sans", "I", 8.2)
        self.set_x(MARGIN_L)
        self.multi_cell(CONTENT_W, 4.8, f"  {text}", border=1, fill=True, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_draw_color(*BLACK)
        self.ln(1)

    def code(self, text):
        """Bloc de commande/monospace sur fond gris."""
        self.ln(1)
        self.set_fill_color(*GREY_LIGHT)
        self.set_draw_color(*GREY_BORDER)
        self.set_line_width(0.3)
        self.set_font("Mono", "", 8)
        self.set_x(MARGIN_L)
        self.multi_cell(CONTENT_W, 4.6, text, border=1, fill=True, new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_draw_color(*BLACK)
        self.ln(1)

    def title_page(self, title_lines, subtitle_lines):
        self.add_page()
        self.set_y(30)
        self.set_draw_color(*GREY_DARK)
        self.set_line_width(0.8)
        self.line(MARGIN_L, self.get_y(), PAGE_W - MARGIN_R, self.get_y())
        self.ln(7)
        self.set_text_color(*BLUE_DARK)
        for i, line in enumerate(title_lines):
            self.set_font("Sans", "B", 20 if i == 0 else 16)
            self.cell(0, 11, line, align="C", new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.ln(3)
        self.set_draw_color(*GREY_DARK)
        self.line(MARGIN_L, self.get_y(), PAGE_W - MARGIN_R, self.get_y())
        self.ln(8)
        self.set_text_color(*BLACK)
        self.set_font("Sans", "B", 10.5)
        for line in subtitle_lines:
            self.cell(0, 6.5, line, align="C", new_x=XPos.LMARGIN, new_y=YPos.NEXT)
        self.set_text_color(*BLACK)

    def wrap_table(self, headings, rows, widths, align=None, size=7.6, row_colors=None):
        self.set_fill_color(*WHITE)
        headings_style = FontFace(family="Sans", emphasis="B", color=WHITE, fill_color=GREY_DARK, size_pt=size + 0.4)
        with self.table(
            col_widths=widths, text_align=(align or ["LEFT"] * len(widths)),
            headings_style=headings_style, line_height=4.0, first_row_as_headings=True,
            cell_fill_mode="ROWS", cell_fill_color=GREY_LIGHT,
            borders_layout="ALL", padding=1.1, num_heading_rows=1,
        ) as table:
            row = table.row()
            for hdg in headings:
                row.cell(hdg)
            self.set_font("Sans", "", size)
            for idx, r in enumerate(rows):
                row = table.row()
                bg = row_colors[idx] if row_colors else None
                for val in r:
                    if bg:
                        row.cell(str(val), style=FontFace(family="Sans", emphasis="", color=BLACK, fill_color=bg, size_pt=size))
                    else:
                        row.cell(str(val))
        self.set_fill_color(*WHITE)
