"""A synthetic multi-tab Excel export for the mounted browser fixture."""
import io
import sys
import zipfile

mode = sys.argv[1]
assert mode in ("bad", "ok", "formula")
output = io.BytesIO()
main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
rows = []
def row(number, fields):
    values = []
    for letter, value in fields.items():
        cell = f'<is><t>{value}</t></is>'
        if value == "FORMULA":
            cell = '<f>1+1</f><v>2</v>'
        values.append(f'<c r="{letter}{number}" t="inlineStr">{cell}</c>')
    rows.append(f'<row r="{number}">'+''.join(values)+'</row>')

row(2, dict(zip('ABCDEFGHIJK', ['Component name', 'Item code', 'Size or variant', 'Unit',
    'Test A', 'Test B', 'Test C', 'Test D', 'Test E', 'Test F', 'Decision']),AF='Verify before use'))
for n in range(3, 88):
    code = 'MISSING' if mode=='bad' and n==87 else f'PART-{n}'
    qty = ('TBD' if mode=='bad' else 'FORMULA') if n==87 and mode!='ok' else '1.25'
    row(n, {'A': f'Sample {n}', 'B':code, 'D':'Nos', 'E':qty, 'K':'Keep', 'L':'FORMULA', 'N':str(n+100)})
with zipfile.ZipFile(output,'w',zipfile.ZIP_DEFLATED) as z:
    z.writestr('xl/workbook.xml',f'<workbook xmlns="{main}" xmlns:r="{rel}"><sheets><sheet name="Guide" r:id="rId1"/><sheet name="BOM review" r:id="rId2"/></sheets></workbook>')
    z.writestr('xl/_rels/workbook.xml.rels',f'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId2" Target="worksheets/sheet2.xml" Type="{rel}/worksheet"/></Relationships>')
    z.writestr('xl/worksheets/sheet1.xml',f'<worksheet xmlns="{main}"><sheetData/></worksheet>')
    z.writestr('xl/worksheets/sheet2.xml',f'<worksheet xmlns="{main}"><sheetData>'+''.join(rows)+'</sheetData></worksheet>')
sys.stdout.buffer.write(output.getvalue())
