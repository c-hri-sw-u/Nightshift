# Builds Nightshift-website/website/figures.js from the lab's two figures (c-hri-sw-u.github.io/src/components/lab):
# their markup, their style in the dark (the site's only light), their script as it is; "Music app A" is Spotify here
import re, json, pathlib
LAB = pathlib.Path('/Users/chriswu/Documents/GitHub/c-hri-sw-u.github.io/src/components/lab')
OUT = pathlib.Path('/Users/chriswu/Documents/GitHub/Nightshift-website/website/figures.js')
def parts(name):
    s = (LAB / f'{name}.astro').read_text()
    body = s.split('---', 2)[2]
    html = body[:body.index('<style is:inline>')].strip()
    css = re.search(r'<style is:inline>(.*?)</style>', body, re.S).group(1)
    js = re.search(r'<script is:inline>(.*?)</script>', body, re.S).group(1).strip()
    return html, css, js
bar_html, bar_css, _ = (lambda b: (b[:b.index('<style is:inline>')].strip(), re.search(r'<style is:inline>(.*?)</style>', b, re.S).group(1), None))((LAB / 'LabPlayBar.astro').read_text().split('---', 2)[2])
DARK = '--fg: #f0efeb; --dim: #a9a9a6; --bg: #000; --chip: #1d1d1f;'
figs, css_all = {}, [bar_css]
for key, name in [('minute', 'NightshiftMinute'), ('tap', 'NightshiftTap')]:
    html, css, js = parts(name)
    html = html.replace('<LabPlayBar />', bar_html).replace('{`${N}/site/img/covers/2.jpg`}', '"img/covers/2.jpg"')
    assert '{' not in re.sub(r'<style.*', '', html) or key == 'minute', 'an Astro expression is left'
    css = '\n'.join(l for l in css.split('\n') if "[data-style='b']" not in l)
    css = css.replace('.nsminute { margin: 0 auto;', '.nsminute { margin: 0 auto; ' + DARK).replace('.nstap { margin: 0 auto;', '.nstap { margin: 0 auto; ' + DARK)
    for f in (html, css, js): pass
    html, js = html.replace('Music app A', 'Spotify'), js.replace('Music app A', 'Spotify')
    # The app's words since 0.3.0
    for old, new in [('PITCH', 'Pitch'), ('NEXT READY', 'Next ready')]:
        html, js = html.replace(old, new), js.replace(old, new)
    figs[key] = {'html': html, 'js': js}
    css_all.append(css)
out = ['// Two pictures for the questions: a minute behind, as a timeline to play, pause and drag; and where the sound goes,',
       '// without Nightshift and with it. Made for the work page on gochris.work and brought here as they are, by a script',
       '// (tools/figures.py: their markup, their style in the dark, their script); a [data-fig] box gets the picture of its name.',
       '(() => {',
       f'  const style = document.createElement(\'style\'); style.textContent = {json.dumps("".join(css_all))}; document.head.append(style);',
       '  const FIGS = {']
for k, v in figs.items():
    out.append(f'    {k}: {{ html: {json.dumps(v["html"])}, run() {{\n' + v['js'] + '\n    } },')
out += ['  };',
        '  for (const box of document.querySelectorAll(\'[data-fig]\')) { const f = FIGS[box.dataset.fig]; if (!f) continue; box.innerHTML = f.html; f.run(); }',
        '})();', '']
OUT.write_text('\n'.join(out))
print(OUT, len(OUT.read_text()))
