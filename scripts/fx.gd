class_name Fx
extends RefCounted
## Shaders and shared materials: the animated sky, the additive light layer
## and the full-screen finish (lens fringe, vignette, impact punch).

const SKY := """
shader_type canvas_item;
uniform vec3 sky_a;
uniform vec3 sky_b;
uniform vec3 ridge;
uniform vec3 glow;
uniform vec2 orb = vec2(0.72, 0.28);
uniform float stars = 1.0;
uniform float aurora = 0.5;
uniform float haze = 0.25;
uniform int style = 0;   // 0 forest, 1 ice, 2 volcano, 3 clouds, 4 ruins, 5 city

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

void fragment() {
	vec2 uv = UV;
	vec2 p = vec2(uv.x * 1.7778, uv.y);
	vec3 col = mix(sky_a, sky_b, smoothstep(0.0, 1.0, uv.y));

	// drifting bands of light high in the sky
	float n = fbm(vec2(p.x * 1.4 + TIME * 0.025, p.y * 3.2 - TIME * 0.012));
	float n2 = fbm(vec2(p.x * 2.6 - TIME * 0.018, p.y * 5.0 + 9.0));
	col += glow * smoothstep(0.42, 0.85, n) * (1.0 - uv.y) * aurora * (0.45 + 0.4 * n2);

	// stars that twinkle
	vec2 cell = floor(p * 95.0);
	float h = hash(cell);
	float tw = 0.55 + 0.45 * sin(TIME * (1.0 + h * 3.0) + h * 40.0);
	col += stars * step(0.986, h) * smoothstep(0.4, 0.0, length(fract(p * 95.0) - 0.5)) * tw * (1.0 - uv.y * 0.9);

	// sun or moon with a wide halo and slow rays
	vec2 o = vec2(orb.x * 1.7778, orb.y);
	float d = distance(p, o);
	float ang = atan(p.y - o.y, p.x - o.x);
	float rays = 0.5 + 0.5 * sin(ang * 9.0 + TIME * 0.15) * sin(ang * 5.0 - TIME * 0.1);
	col += glow * (0.5 * smoothstep(0.55, 0.0, d) * (0.75 + 0.25 * rays) + 0.9 * smoothstep(0.072, 0.062, d));

	float ridge_y = 0.56;

	if (style == 1) {
		// curtains of northern light
		float a = fbm(vec2(p.x * 2.0 + TIME * 0.05, TIME * 0.03));
		float curtain = smoothstep(0.0, 1.0, 1.0 - abs(uv.y - (0.16 + a * 0.28)) * 5.0);
		curtain *= 0.55 + 0.45 * sin(p.x * 38.0 + a * 22.0 + TIME * 0.4);
		col += mix(glow, vec3(0.35, 1.0, 0.6), a) * curtain * 0.55;
		// ice spires
		for (int i = 0; i < 2; i++) {
			float fi = float(i);
			float x = p.x * (3.0 + fi * 2.5) + fi * 4.7 + TIME * 0.003 * (fi + 1.0);
			float f = fract(x);
			float amp = 0.12 + 0.28 * hash(vec2(floor(x), fi));
			float top = 0.66 + fi * 0.08 - (1.0 - abs(f - 0.5) * 2.0) * amp;
			vec3 ice = mix(sky_b, ridge, 0.35 + fi * 0.3) + vec3(0.25) * step(f, 0.5) * (1.0 - fi * 0.4);
			col = mix(col, ice, smoothstep(top - 0.003, top + 0.003, uv.y) * 0.9);
		}
		ridge_y = 0.7;
	} else if (style == 2) {
		// a volcano with a glowing mouth, smoke and lava runs
		float cx = 0.5 * 1.7778;
		float cone = 0.36 + abs(p.x - cx) * 0.85 + (fbm(vec2(p.x * 6.0, 3.0)) - 0.5) * 0.06;
		cone = max(cone, 0.40);
		float smoke = fbm(vec2(p.x * 3.0 + sin(uv.y * 5.0) * 0.2, uv.y * 4.0 + TIME * 0.12));
		float plume = smoothstep(0.32, 0.0, abs(p.x - cx - (0.4 - uv.y) * 0.25)) * smoothstep(0.42, 0.05, uv.y);
		col = mix(col, vec3(0.08, 0.04, 0.06), plume * smoothstep(0.35, 0.75, smoke) * 0.75);
		col += glow * smoothstep(0.3, 0.0, distance(p, vec2(cx, 0.4))) * (0.8 + 0.2 * sin(TIME * 2.3));
		float m = smoothstep(cone - 0.003, cone + 0.003, uv.y);
		vec3 rock = mix(ridge * 0.8, ridge * 0.35, clamp((uv.y - cone) * 2.0, 0.0, 1.0));
		float veins = smoothstep(0.035, 0.0, abs(fbm(vec2(p.x * 9.0, uv.y * 2.5 - TIME * 0.05)) - 0.5));
		rock += vec3(1.0, 0.42, 0.08) * veins * smoothstep(0.75, 0.42, uv.y) * (0.7 + 0.3 * sin(TIME * 1.7 + p.x * 5.0));
		col = mix(col, rock, m);
		ridge_y = 0.72;
	} else if (style == 3) {
		// banks of cloud, lit from above
		for (int i = 0; i < 4; i++) {
			float fi = float(i);
			float c = fbm(vec2(p.x * (1.2 + fi * 0.7) + TIME * 0.015 * (fi + 1.0) + fi * 9.0, fi * 3.0));
			float top = 0.42 + fi * 0.15 - c * 0.32;
			float m = smoothstep(top - 0.01, top + 0.02, uv.y);
			vec3 cc = mix(vec3(0.98, 0.86, 0.84), sky_b, clamp((uv.y - top) * 2.6, 0.0, 1.0) * 0.9);
			cc = mix(cc, ridge, 0.28 + fi * 0.1) * (0.8 - fi * 0.04);
			cc += glow * 0.3 * smoothstep(0.035, 0.0, uv.y - top);
			col = mix(col, cc, m * (0.75 + fi * 0.08));
		}
		ridge_y = 3.0;
	} else if (style == 4) {
		// broken columns of an old temple
		for (int i = 0; i < 2; i++) {
			float fi = float(i);
			float x = p.x * (2.6 + fi * 1.6) + fi * 3.3 + TIME * 0.003 * (fi + 1.0);
			float id = floor(x);
			float f = fract(x) - 0.5;
			float hh = hash(vec2(id, fi + 4.0));
			float top = 0.22 + fi * 0.12 + hh * 0.3;
			float shaft = step(abs(f), 0.085) * step(top, uv.y);
			float cap = step(abs(f), 0.125) * step(top, uv.y) * step(uv.y, top + 0.028);
			float keep = step(0.28, hh);
			vec3 stone = mix(sky_b, ridge, 0.5 + fi * 0.22) * (0.9 + 0.1 * sin(f * 150.0));
			stone += glow * 0.22 * smoothstep(0.085, -0.085, f) * (1.0 - fi * 0.4);
			col = mix(col, stone, max(shaft, cap) * keep);
		}
		ridge_y = 0.66;
	} else if (style == 5) {
		// a skyline with lit windows over a glowing grid
		for (int i = 0; i < 2; i++) {
			float fi = float(i);
			float x = p.x * (8.0 + fi * 6.0) + fi * 2.7 + TIME * 0.004 * (fi + 1.0);
			float id = floor(x);
			float f = fract(x);
			float hh = hash(vec2(id, fi + 9.0));
			float top = 0.74 - (0.12 + hh * 0.38) * (1.0 - fi * 0.35);
			float m = step(top, uv.y) * step(0.06, f) * step(uv.y, 0.78);
			vec3 wall = mix(sky_a, ridge, 0.25 + fi * 0.3);
			vec2 w = vec2(floor(f * 4.0), floor(uv.y * 70.0));
			float lit = step(0.62, hash(w + id * 13.0 + fi)) * step(0.2, fract(f * 4.0)) * step(0.35, fract(uv.y * 70.0));
			lit *= 0.6 + 0.4 * sin(TIME * (0.5 + hash(w) * 2.0) + hash(w + 3.0) * 20.0);
			wall += mix(glow, vec3(0.2, 0.95, 0.9), step(0.5, hash(vec2(id, 2.0)))) * lit * (0.75 - fi * 0.3);
			col = mix(col, wall, m);
		}
		float gy = uv.y - 0.78;
		if (gy > 0.0) {
			float z = 0.06 / (gy + 0.004);
			float gx = (uv.x - 0.5) * z * 9.0;
			float lines = smoothstep(0.42, 0.49, abs(fract(gx) - 0.5)) + smoothstep(0.40, 0.49, abs(fract(z * 2.0 + TIME * 0.6) - 0.5));
			col = mix(sky_a * 0.6, col, 0.15);
			col += glow * clamp(lines, 0.0, 1.0) * smoothstep(0.0, 0.08, gy) * 0.55;
			col += glow * smoothstep(0.03, 0.0, gy) * 0.6;
		}
		ridge_y = 3.0;
	} else {
		// forest: tall trunks, leaves overhead and shafts of light
		float shaft = 0.5 + 0.5 * sin((p.x + uv.y * 0.55) * 7.0 + TIME * 0.12);
		col += glow * pow(shaft, 6.0) * (1.0 - uv.y) * 0.16;
		for (int i = 0; i < 2; i++) {
			float fi = float(i);
			float x = p.x * (2.0 + fi * 1.4) + fi * 5.1 + TIME * 0.003 * (fi + 1.0);
			float id = floor(x);
			float f = fract(x) - 0.5;
			float hh = hash(vec2(id, fi + 2.0));
			float wdt = 0.07 + 0.09 * hh + (uv.y - 0.5) * 0.04;
			float m = smoothstep(wdt, wdt - 0.015, abs(f + sin(uv.y * 5.0 + id) * 0.02)) * step(0.3, hh);
			vec3 bark = mix(sky_a, ridge, 0.35 + fi * 0.3) * (0.85 + 0.15 * noise(vec2(f * 60.0, uv.y * 8.0)));
			bark += glow * 0.1 * smoothstep(wdt, 0.0, f + wdt * 0.5);
			col = mix(col, bark, m * 0.92);
		}
		float leaves = fbm(vec2(p.x * 4.0 + TIME * 0.01, 1.0)) * 0.2 + 0.1;
		col = mix(col, mix(sky_a, ridge, 0.5) * 0.7, smoothstep(leaves + 0.02, leaves - 0.02, uv.y));
		ridge_y = 0.64;
	}

	// ridges in front, the far ones drift slower
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float top = ridge_y + fi * 0.13 - fbm(vec2(p.x * (1.1 + fi * 0.9) + fi * 7.3 + TIME * 0.004 * (fi + 1.0), fi)) * 0.34;
		float m = smoothstep(top - 0.003, top + 0.003, uv.y);
		vec3 rc = mix(mix(sky_b, ridge, 0.4 + fi * 0.27), ridge * 0.55, clamp((uv.y - top) * 1.8, 0.0, 1.0));
		rc += glow * 0.12 * smoothstep(0.03, 0.0, uv.y - top) * (1.0 - fi * 0.3);
		col = mix(col, rc, m);
	}

	// low mist
	float mist = fbm(vec2(p.x * 2.0 + TIME * 0.03, uv.y * 6.0));
	col = mix(col, mix(sky_b, glow, 0.25), smoothstep(0.62, 1.05, uv.y) * haze * (0.6 + 0.8 * mist));
	COLOR = vec4(col, 1.0);
}
"""

const POST := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float punch = 0.0;
uniform vec2 wave_at = vec2(0.5, 0.5);
uniform float wave = -1.0;      // 0..1 while a shockwave runs
uniform vec2 orb = vec2(0.5, 0.3);          // where the sun or moon is
uniform vec3 ray_color = vec3(0.0);
uniform float bright = 1.0;                 // lower in arenas with a light sky
uniform float heat = 0.0;                   // match point: the edges glow

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	// a ring that bends the picture as it spreads from an impact
	if (wave >= 0.0) {
		vec2 dv = (uv - wave_at) * vec2(1.7778, 1.0);
		float dist = length(dv);
		float ring = exp(-pow((dist - wave * 0.42) / 0.035, 2.0)) * (1.0 - wave);
		uv += normalize(dv + vec2(0.0001)) * ring * 0.022;
	}
	vec2 c = uv - 0.5;
	float r2 = dot(c, c);
	float fringe = (0.0010 + punch * 0.0055) * r2 * 4.0;
	vec3 col;
	col.r = texture(screen, uv + c * fringe).r;
	col.g = texture(screen, uv).g;
	col.b = texture(screen, uv - c * fringe).b;
	// bloom: bright parts of the blurred picture spill over
	vec3 soft = textureLod(screen, uv, 2.5).rgb * 0.5 + textureLod(screen, uv, 4.0).rgb * 0.3
		+ textureLod(screen, uv, 5.5).rgb * 0.2;
	col += max(soft - mix(0.62, 0.42, bright), 0.0) * 0.75 * bright;
	// shafts of light from the sun or moon: bright sky leaks towards the
	// viewer, and platforms in the way cast long shadows into it
	vec2 to_orb = orb - uv;
	float shafts = 0.0;
	for (int i = 1; i <= 10; i++) {
		vec3 smp = textureLod(screen, uv + to_orb * (float(i) / 10.0) * 0.85, 3.0).rgb;
		shafts += max(dot(smp, vec3(0.3333)) - 0.55, 0.0) * (1.0 - float(i) / 14.0);
	}
	col += ray_color * shafts * 0.085 * bright;
	col = mix(col, col * col * (3.0 - 2.0 * col), 0.25);
	col *= 1.0 - r2 * 0.62;
	col += vec3(1.0, 0.3, 0.12) * heat * r2 * (0.55 + 0.3 * sin(TIME * 5.0)) * 0.55;
	col += punch * 0.05;
	col += (hash(uv * 700.0 + TIME) - 0.5) * 0.018;
	COLOR = vec4(col, 1.0);
}
"""

static var _glow: Texture2D
static var _add: CanvasItemMaterial
static var _sky: Shader
static var _post: Shader


## A soft round blob, white in the middle and clear at the rim.
static func glow_tex() -> Texture2D:
	if _glow == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.32), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_glow = t
	return _glow


static func add_mat() -> CanvasItemMaterial:
	if _add == null:
		_add = CanvasItemMaterial.new()
		_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add


## Draws a light. Meant for a canvas item that uses add_mat().
static func light(ci: CanvasItem, pos: Vector2, radius: float, col: Color) -> void:
	ci.draw_texture_rect(glow_tex(), Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, col)


static func _v3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## The animated sky of a theme, as a 640 x 360 rectangle.
static func sky(th: Dictionary) -> ColorRect:
	if _sky == null:
		_sky = Shader.new()
		_sky.code = SKY
	var m := ShaderMaterial.new()
	m.shader = _sky
	m.set_shader_parameter("sky_a", _v3(th.sky_a))
	m.set_shader_parameter("sky_b", _v3(th.sky_b))
	m.set_shader_parameter("ridge", _v3(th.deco))
	m.set_shader_parameter("glow", _v3(th.glow))
	m.set_shader_parameter("orb", th.orb)
	m.set_shader_parameter("stars", th.stars)
	m.set_shader_parameter("aurora", th.aurora)
	m.set_shader_parameter("haze", th.haze)
	m.set_shader_parameter("style", th.style)
	var r := ColorRect.new()
	r.material = m
	r.size = Vector2(Cfg.W, Cfg.H)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## The full-screen finish. Set its "punch" parameter to 1 on an impact.
static func post() -> ColorRect:
	if _post == null:
		_post = Shader.new()
		_post.code = POST
	var m := ShaderMaterial.new()
	m.shader = _post
	var r := ColorRect.new()
	r.material = m
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
