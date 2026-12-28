// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The look of the add-on's own pages (checkout, admin): dark, like Aris.

import { esc, html } from './util.js';
import { studioName } from './db.js';

export const STYLE = `
:root{--bg:#17161A;--paper:#1E1D22;--card:#252429;--line:#3A3940;--ink:#F2F0F5;--soft:#CFCCD6;--quiet:#A9A6B2;
  --blue:#A9C8F0;--blue-ink:#14304F;--gold:#F2B65A;--gold-ink:#3D2606;--green:#B8DFCF;--red:#F2B8AE}
*{box-sizing:border-box}
html,body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.5 Figtree,system-ui,sans-serif}
a{color:var(--blue)}
h1{font:800 34px/1.05 'Bricolage Grotesque',Figtree,sans-serif;letter-spacing:-.5px;margin:0 0 10px}
h2{font:800 20px 'Bricolage Grotesque',Figtree,sans-serif;margin:0 0 12px}
p{margin:0 0 12px;color:var(--soft);text-wrap:pretty}
.quiet{color:var(--quiet);font-size:13px}
.kicker{font:600 11px Oswald,Figtree,sans-serif;letter-spacing:2px;text-transform:uppercase;color:var(--blue)}
.wrap{max-width:1080px;margin:0 auto;padding:28px 20px 60px}
.center{max-width:460px;margin:12vh auto 0;padding:0 20px;text-align:center}
.mark{width:56px;height:56px;border-radius:28px;margin:0 auto 18px;display:flex;align-items:center;justify-content:center;font-size:26px}
.mark.ok{background:#1E2A22;color:var(--green)}
.tag{display:inline-block;font:700 12px Figtree;padding:4px 10px;border-radius:12px;background:#3D2E14;color:var(--gold);margin-bottom:14px}
.price{font:800 30px 'Bricolage Grotesque',Figtree,sans-serif;color:var(--gold)}
.button,button{display:inline-flex;align-items:center;justify-content:center;gap:8px;height:42px;padding:0 22px;border-radius:21px;
  border:0;background:var(--blue);color:var(--blue-ink);font:700 15px Figtree,sans-serif;text-decoration:none;cursor:pointer}
button.ghost,.button.ghost{background:transparent;border:1.5px solid #4A4950;color:var(--ink);height:36px;padding:0 16px;font-size:13px}
button.danger{background:transparent;border:1.5px solid #8A4B42;color:var(--red);height:36px;padding:0 16px;font-size:13px}
.card{background:var(--card);border-radius:20px;padding:20px 22px;margin-bottom:16px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr));gap:16px}
label{display:flex;flex-direction:column;gap:5px;font:600 12px Figtree,sans-serif;color:var(--quiet)}
input,textarea,select{width:100%;border-radius:10px;border:1.5px solid #44434A;background:#1B1A1F;color:var(--ink);
  font:600 14px Figtree,sans-serif;padding:9px 12px}
textarea{min-height:90px;font-weight:500;line-height:1.45}
.row{display:flex;gap:12px;align-items:center;flex-wrap:wrap}
.fields{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(200px,100%),1fr));gap:12px;margin-bottom:12px}
.state{font:700 12px Figtree;padding:3px 10px;border-radius:12px;background:#34333A;color:var(--soft);white-space:nowrap}
.state.ok{background:#1E2A22;color:var(--green)}.state.wait{background:#3D2E14;color:var(--gold)}.state.bad{background:#3A1F1C;color:var(--red)}
table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:10px 8px;border-top:1px solid var(--line);font-size:14px}
th{font:600 11px Oswald,Figtree,sans-serif;letter-spacing:1.5px;text-transform:uppercase;color:var(--quiet);border-top:0}
code{font:600 13px ui-monospace,monospace;background:#1B1A1F;padding:2px 6px;border-radius:6px;word-break:break-all}
`;

export function page(env, title, content, status = 200) {
    return html(`<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<title>${esc(title)} · ${esc(studioName(env))}</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Figtree:wght@400;500;600;700;800&family=Bricolage+Grotesque:opsz,wght@12..96,800&family=Oswald:wght@600&display=swap" rel="stylesheet">
<style>${STYLE}</style></head><body>${content}</body></html>`, status);
}
