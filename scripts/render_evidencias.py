"""Convierte evidencias/*.txt (salida literal de demo.ps1) en imágenes capturas/NN-*.png.

No modifica el texto: solo lo colorea para que se lea mejor en el informe.
Uso: python scripts/render_evidencias.py
"""
import html, pathlib, subprocess, tempfile

raiz = pathlib.Path(__file__).resolve().parent.parent
ESTILO = """body{margin:0;background:#101418;color:#d7dde4;padding:22px 26px;display:inline-block;
font:14px/1.45 'Cascadia Mono',Consolas,monospace}pre{margin:0;font:inherit}
.t{color:#7cc4ff;font-weight:700}.c{color:#ffe08a}.n{color:#8fa3b5}.e{color:#ff9b8f}"""

def clase(linea):
    if linea.startswith('### '): return 't'
    if linea.startswith('PS> '): return 'c'
    if linea.startswith('# '): return 'n'
    if 'errores HTTP 500:' in linea and not linea.endswith('errores HTTP 500: 0'): return 'e'
    return ''

for txt in sorted((raiz / 'evidencias').glob('*.txt')):
    lineas = txt.read_text('utf-8').rstrip().split('\n')
    cuerpo = '\n'.join(f'<span class="{clase(l)}">{html.escape(l.removeprefix("### "))}</span>' for l in lineas)
    ancho = max(700, int(max(map(len, lineas)) * 8.25) + 56)
    with tempfile.TemporaryDirectory() as tmp:
        pagina = pathlib.Path(tmp) / 'p.html'
        pagina.write_text(f'<meta charset="utf-8"><style>{ESTILO}</style><body><pre>{cuerpo}</pre>', 'utf-8')
        subprocess.run(['node', str(raiz / 'scripts/captura.mjs'), pagina.as_uri(),
                        str(raiz / f'capturas/{txt.stem}.png'), '1', str(ancho), '100'], check=True)
    # Alto real del PNG (cabecera IHDR): si falta texto, la captura no vale
    alto = int.from_bytes((raiz / f'capturas/{txt.stem}.png').read_bytes()[20:24], 'big')
    assert alto >= len(lineas) * 20 * 1.5, f'{txt.stem}: captura cortada ({alto} px)'
    print(txt.stem, alto)
