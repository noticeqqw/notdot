from docx import Document
from docx.shared import Mm
from openpyxl import Workbook
from pptx import Presentation
from pptx.util import Inches
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
from lxml import etree as ET

def store(doc,kind):
    buffer=BytesIO()
    doc.save(buffer)
    with ZipFile(buffer) as src, ZipFile(Path(__file__).with_name('Templates') / ('Blank.' + kind),'w',ZIP_DEFLATED) as out:
        for path in src.namelist():
            if path.startswith(('docProps/', 'customXml/','word/glossary/','word/printerSettings/')): continue
            data=src.read(path)
            if path.endswith('.rels') or path=='[Content_Types].xml':
                root=ET.fromstring(data)
                for el in list(root):
                    item=el.get('PartName',el.get('Target','')).lstrip('./')
                    if item.startswith(('docProps/','customXml/')) or el.get('Extension') in ['jpeg','jpg']:
                        root.remove(el)
                    else: assert el.get('TargetMode')!='External'
                data=ET.tostring(root, encoding='UTF-8',xml_declaration=True,standalone=True)
            if kind=='pptx' and path.startswith(('ppt/slideLayouts/slideLayout','ppt/slideMasters/slideMaster')):
                root=ET.fromstring(data)
                for shape in root.iter('{http://schemas.openxmlformats.org/drawingml/2006/main}xfrm'):
                    for el in shape:
                        for k in ('x','cx','chX','chCx'):
                            if k in el.attrib: el.set(k,str(round(int(el.get(k))*4/3)))
                data=ET.tostring(root, encoding='UTF-8',xml_declaration=True,standalone=True)
            out.writestr(path,data)
doc=Document()
doc.sections[0].page_width=Mm(210)
doc.sections[0].page_height=Mm(297)
doc.add_paragraph()
store(doc,'docx')
book=Workbook()
book.active.title='Лист1'
store(book,'xlsx')
slides=Presentation()
slides.slide_width=12192000
slides.slide_height=6858000
slides._element.sldSz.set('type','screen16x9')
slides.slides.add_slide(slides.slide_layouts[0])
store(slides,'pptx')
