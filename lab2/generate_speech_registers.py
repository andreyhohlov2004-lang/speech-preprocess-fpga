"""Generate the RTL, local HTML reference and Word reference from one RDL map."""

import argparse
import json
import re
import shutil
import sys
from pathlib import Path


HERE = Path(__file__).resolve().parent
LAB_ENV = HERE / 'peakrdl' / 'Lib' / 'site-packages'
if LAB_ENV.is_dir():
    sys.path.append(str(LAB_ENV))

from peakrdl_html import HTMLExporter
from peakrdl_regblock import RegblockExporter
from peakrdl_regblock.cpuif.avalon import Avalon_Cpuif_flattened
from peakrdl_regblock.udps import ALL_UDPS
from systemrdl import RDLCompiler


def make_html_local(site):
    """Keep PeakRDL navigation and search available when opened as a local file."""
    files = {}
    for folder, extension in (('content', '*.html'), ('data', '*.json'), ('search', '*.json')):
        for file in sorted((site / folder).glob(extension)):
            files[file.relative_to(site).as_posix()] = file.read_text(encoding='utf-8')
    data = json.dumps(files, ensure_ascii=False)
    (site / 'js' / 'offline.js').write_text('''const localFiles = %s;
const fetchFromBrowser = window.fetch.bind(window);
if (window.location.protocol === 'file:') {
    window.fetch = function (path, options) {
        const relative = String(path).split('?')[0];
        if (Object.prototype.hasOwnProperty.call(localFiles, relative)) {
            return Promise.resolve(new Response(localFiles[relative]));
        }
        return fetchFromBrowser(path, options);
    };
}
const MathJax = {Hub: {Queue() {}}};
''' % data, encoding='utf-8')
    index = site / 'index.html'
    html = index.read_text(encoding='utf-8')
    html = re.sub(r'<script async src="[^\"]*MathJax\.js"></script>\s*'
                  r'<script type="text/x-mathjax-config">.*?</script>',
                  '<script src="js/offline.js"></script>', html, count=1, flags=re.S)
    index.write_text(html, encoding='utf-8')


def style_register_rtl(source):
    # Packed structs are required by the Quartus version used for this project.
    source = re.sub(r'\bstruct\s*\{', 'struct packed {', source)
    source = re.sub(r'\bwire\b', 'logic', source)
    ports = {'rst': 'i_srst', 'hwif_in': 'i_hwif', 'hwif_out': 'o_hwif'}
    for direction, name in re.findall(r'^ +(input|output) +[^\n]+? +(\w+) *,?$', source, re.M):
        ports.setdefault(name, ('i_' if direction == 'input' else 'o_') + name)
    names = r'\b(?:' + '|'.join(ports) + r')\b'
    source = re.sub(names, lambda match: ports[match[0]], source)
    source = re.sub(r'^ +', lambda match: ' ' * (len(match[0]) // 2), source, flags=re.M)
    declarations = r'^ {4}(input|output) +(\S+)(?: +(\[[^]]+\]))? +(\w+,?)$'
    source = re.sub(declarations, lambda match:
                    f'  {match[1]:6} {match[2]:5} {(match[3] or ""):6} {match[4]}',
                    source, flags=re.M)
    source = re.sub(r'^  \);', ');', source, count=1, flags=re.M)
    source = re.sub(r'\b(if|for|case)\( *(.*?) *\)(?= *begin\b)',
                    r'\1( \2 )', source)
    source = re.sub(r'@\( *(posedge [^\n)]*?) *\)', r'@( \1 )', source)
    return source


def generate_map(export_rtl, export_html, export_doc):
    compiler = RDLCompiler()
    for udp in ALL_UDPS:
        compiler.register_udp(udp)
    compiler.compile_file(str(HERE / 'speech_registers.rdl'))
    root = compiler.elaborate()

    if export_rtl:
        target = HERE / 'gen_files'
        RegblockExporter().export(root, str(target), cpuif_cls=Avalon_Cpuif_flattened,
                                  retime_read_response=True, err_if_bad_addr=True, err_if_bad_rw=True)
        for name in ('speech_registers_pkg.sv', 'speech_registers.sv'):
            file = target / name
            source = file.read_text(encoding='utf-8')
            file.write_text(style_register_rtl(source), encoding='utf-8', newline='\n')
        project = HERE.parent / 'lab1' / 'speech_preprocess'
        if (project / 'speech_preprocess_avalon.qsf').is_file():
            destination = project / 'registers'
            destination.mkdir(exist_ok=True)
            for name in ('speech_registers_pkg.sv', 'speech_registers.sv'):
                shutil.copyfile(target / name, destination / name)

    if export_html:
        site = HERE / 'output' / 'speech_preprocess'
        HTMLExporter().export(root, str(site))
        make_html_local(site)

    if export_doc:
        from speech_register_document import write_document
        write_document(root, HERE / 'speech_registers.docx')

    print(f'{sum(1 for _ in root.top.registers())} registers generated from {HERE / "speech_registers.rdl"}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rtl-only', action='store_true', help='generate only the register RTL')
    parser.add_argument('--no-docx', action='store_true', help='generate RTL and HTML without Word')
    args = parser.parse_args()
    generate_map(True, not args.rtl_only, not args.rtl_only and not args.no_docx)
