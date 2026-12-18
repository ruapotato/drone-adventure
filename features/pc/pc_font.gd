extends RefCounted
## The one font the house computers draw with: a monospaced system font
## (the terminal lays text out in character cells), shared by every app.
## No font file ships with the game: SystemFont picks the first of these the
## machine has, and falls back to the default UI font.

static var _mono: Font = null


static func mono() -> Font:
	if _mono == null:
		var f = SystemFont.new()
		f.font_names = PackedStringArray(["DejaVu Sans Mono", "Noto Sans Mono", "Liberation Mono", "Consolas", "Menlo", "monospace"])
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_mono = f
	return _mono
