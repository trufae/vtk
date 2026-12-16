module slides

import encoding.html
import os
import vtk
import vtk.app.programs.common

const html_header = '<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>VTK Slides</title>
<style>
* { box-sizing: border-box }
body { margin: 0; background: #111827; color: #f1f5f9; font: 16px system-ui, sans-serif }
main { height: calc(100dvh - 64px); display: grid; place-items: center; overflow: hidden }
.slide { font: min(calc((100vw - 24px) / 78), calc((100dvh - 88px) / 45)) monospace; width: 128ch; overflow: hidden; box-shadow: 0 8px 36px #0008 }
nav { height: 64px; display: flex; justify-content: center; align-items: center; gap: 8px; padding: 8px }
button { font: inherit; color: inherit; background: #263248; border: 1px solid #53627d; border-radius: 6px; padding: .35em .6em }
button:disabled { opacity: .4 }
output { min-width: 4em; text-align: center }
@media print {
  @page { size: landscape; margin: 0 }
  body { background: white; print-color-adjust: exact; -webkit-print-color-adjust: exact }
  main { display: block; height: auto; overflow: visible }
  nav { display: none }
  .slide, .slide[hidden] { display: block; margin: 0 auto; font-size: min(1.25vw, 2.2vh); break-after: page; box-shadow: none }
  .slide:last-child { break-after: auto }
}
</style>
</head>
<body>
<main>
'

const html_footer = '</main>
<nav aria-label="Presentation controls">
<button id="previous" type="button" aria-label="Previous slide">←</button>
<output id="counter" aria-live="polite"></output>
<button id="next" type="button" aria-label="Next slide">→</button>
<button id="fullscreen" type="button">Full screen</button>
<button id="print" type="button">Print</button>
</nav>
<script>
const slides = Array.from(document.querySelectorAll(".slide"));
const previous = document.getElementById("previous");
const next = document.getElementById("next");
const counter = document.getElementById("counter");
let current = 0;
function showSlide(index) {
  slides[current].hidden = true;
  current = Math.max(0, Math.min(index, slides.length - 1));
  slides[current].hidden = false;
  counter.textContent = (current + 1) + " / " + slides.length;
  previous.disabled = current === 0;
  next.disabled = current === slides.length - 1;
}
previous.addEventListener("click", () => showSlide(current - 1));
next.addEventListener("click", () => showSlide(current + 1));
const fullscreen = document.getElementById("fullscreen");
fullscreen.hidden = !document.fullscreenEnabled;
fullscreen.addEventListener("click", () => {
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  else document.documentElement.requestFullscreen().catch(() => {});
});
document.getElementById("print").addEventListener("click", () => window.print());
document.addEventListener("keydown", (event) => {
  if (event.altKey || event.ctrlKey || event.metaKey) return;
  if (["ArrowRight", "ArrowDown", "PageDown", " "].includes(event.key)) {
    if (event.key === " " && event.target instanceof HTMLButtonElement) return;
    showSlide(current + 1);
  } else if (["ArrowLeft", "ArrowUp", "PageUp"].includes(event.key)) showSlide(current - 1);
  else if (event.key === "Home") showSlide(0);
  else if (event.key === "End") showSlide(slides.length - 1);
  else return;
  event.preventDefault();
});
showSlide(0);
</script>
</body>
</html>
'

fn write_deck_html(mut out os.File, deck &Deck) ! {
	if !deck.slides.any(!it.hidden) { return error('There are no visible slides to export') }
	out.write_string(html_header)!
	mut screen := vtk.Screen{}
	screen.resize(128, 36)
	mut page := 0
	for slide in deck.slides {
		if slide.hidden { continue }
		page++
		draw_slide(mut screen, vtk.Rect{0, 0, 128, 36}, slide.body, SlidePaint{
			presentation: true
			cache:        &deck.images
			base_dir:     deck.base_dir()
		})
		hidden := if page > 1 { ' hidden' } else { '' }
		title := html.escape(plain_title(slide.body))
		out.write_string('<section class="slide" aria-label="Slide ${page}. ${title}"${hidden}>\n')!
		out.write_string(screen.html_rows())!
		out.write_string('</section>\n')!
	}
	out.write_string(html_footer)!
}

fn (deck &Deck) export_html(mut app vtk.App) {
	stem := if deck.path == '' { 'slides' } else { os.file_name(deck.path).all_before_last('.') }
	path := app.file_save_for(deck.window, 'Export slides as HTML', stem + '.html') or { return }
	if deck.path != '' && os.real_path(path) == os.real_path(deck.path) {
		app.notify('Choose a different file from the editable deck', 2600)
		return
	}
	if !common.confirm_replace(mut app, deck.window, path) { return }
	vtk.save_atomic_with(path, fn [deck] (mut out os.File) ! {
		write_deck_html(mut out, deck)!
	}) or {
		app.msgbox_for(deck.window, 'Could not export slides', err.msg())
		return
	}
	app.notify('Exported ${path}', 1800)
}
