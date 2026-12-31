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

	// three ridges, the far ones drift slower
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float top = 0.56 + fi * 0.13 - fbm(vec2(p.x * (1.1 + fi * 0.9) + fi * 7.3 + TIME * 0.004 * (fi + 1.0), fi)) * 0.34;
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
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float punch = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float r2 = dot(c, c);
	float fringe = (0.0010 + punch * 0.0055) * r2 * 4.0;
	vec3 col;
	col.r = texture(screen, uv + c * fringe).r;
	col.g = texture(screen, uv).g;
	col.b = texture(screen, uv - c * fringe).b;
	col = mix(col, col * col * (3.0 - 2.0 * col), 0.22);
	col *= 1.0 - r2 * 0.6;
	col += punch * 0.05;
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
