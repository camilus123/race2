extends SceneTree
## Packs the atlases that bake.py makes for the graphics card: -s res://tools/peoplebuilder/pack_pictures.gd -- <folder with atlas/>
## Writes data/people/<name>_colour.dds, _relief.dds and _hair.dds.

func _init() -> void:
	var from := OS.get_cmdline_user_args()[0].path_join("atlas")
	for file in DirAccess.get_files_at(from):
		if file.get_extension() != "png":
			continue
		var img := Image.load_from_file(from.path_join(file))
		var kind := file.get_basename().get_slice("_", file.get_basename().get_slice_count("_") - 1)
		var source := Image.COMPRESS_SOURCE_SRGB
		if kind == "normal":
			img.convert(Image.FORMAT_RGB8)
			img.generate_mipmaps(true)
			img.convert(Image.FORMAT_RG8)
			source = Image.COMPRESS_SOURCE_GENERIC
			img.compress(Image.COMPRESS_S3TC, source)        # two channels: BC5
		else:
			img.convert(Image.FORMAT_RGBA8 if kind == "hair" else Image.FORMAT_RGB8)
			img.generate_mipmaps()
			if kind == "hair":
				_keep_cover(img)
			img.compress(Image.COMPRESS_BPTC, source)
		var to := "res://data/people/" + file.get_basename().replace("_color", "_colour").replace("_normal", "_relief") + ".dds"
		img.save_dds(ProjectSettings.globalize_path(to))
		print(to, " ", img.get_size(), " format ", img.get_format())
	quit()


## Thin hair must not vanish with distance: every smaller copy keeps as much that is solid as the picture itself.
func _keep_cover(img: Image) -> void:
	var data := img.get_data()
	var sizes: Array = []
	var w := img.get_width()
	var h := img.get_height()
	var at := 0
	var want := -1.0
	while true:
		var n := w * h
		var a := PackedByteArray()
		a.resize(n)
		for k in n:
			a[k] = data[at + k * 4 + 3]
		if want < 0.0:
			want = 0.0
			for v in a:
				want += 1.0 if v > 100 else 0.0
			want /= n
		elif n >= 16:
			var s := a.duplicate()
			s.sort()
			var edge := clampf(float(s[clampi(roundi(n * (1.0 - want)), 0, n - 1)]), 20.0, 255.0)
			for k in n:
				data[at + k * 4 + 3] = clampi(roundi(a[k] * 100.0 / edge), 0, 255)
		at += n * 4
		if w == 1 and h == 1:
			break
		w = maxi(w / 2, 1)
		h = maxi(h / 2, 1)
	img.set_data(img.get_width(), img.get_height(), true, Image.FORMAT_RGBA8, data)
