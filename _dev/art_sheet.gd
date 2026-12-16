extends SceneTree
# Lays the new pictures out on one sheet, 3x their game size, and saves it.

func _init() -> void:
	var list: Array = [
		Art.cart(0), Art.cart(1), Art.cart(2), Art.tractor(0), Art.tractor(1), Art.handcart(0), Art.handcart(1), Art.handcart(2), Art.handcart(3),
		Art.ambulance(0), Art.ambulance(1), Art.garbage(), Art.buffalo(0), Art.buffalo(1), Art.procession(0, 0), Art.procession(1, 0),
		Art.car("#e8d84a", 4), Art.scooter("#c03030", "#3a6ad0", 3, "#1f1715", "#e05aa0"), Art.scooter("#30a050", "#d0a03a", 4, "#1f1715", "#3a9ad0"),
		Art.stall(0, 0), Art.stall(0, 1), Art.stall(1, 0), Art.stall(1, 2), Art.stall(2, 0), Art.stall(2, 1),
		Art.power(0), Art.power(1), Art.power(2), Art.power(3), Art.power(4), Art.leg(),
	]
	var k := 3.0
	var sheet := Image.create(1500, 560, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("5a5852"))
	var x := 10
	var y := 10
	var row_h := 0
	for t: ImageTexture in list:
		var img := t.get_image()
		var w := int(img.get_width() / Art.SS * k)
		var h := int(img.get_height() / Art.SS * k)
		img.resize(w, h, Image.INTERPOLATE_LANCZOS)
		if x + w > 1490:
			x = 10
			y += row_h + 14
			row_h = 0
		sheet.blend_rect(img, Rect2i(0, 0, w, h), Vector2i(x, y))
		x += w + 14
		row_h = maxi(row_h, h)
	sheet.save_png(OS.get_cmdline_user_args()[0])
	quit()
