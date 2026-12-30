shader_type sky;
uniform vec3 sun_dir = vec3(-0.96, 0.08, 0.26);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), u.x),
		mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), u.x), u.y);
}

float clouds(vec2 p) {
	return noise(p)*0.55 + noise(p*2.08)*0.25 + noise(p*4.29)*0.12
		+ noise(p*8.6)*0.055 + noise(p*17.53)*0.025;
}

void sky() {
	float y = max(EYEDIR.y, 0.0);
	float angle = acos(clamp(dot(EYEDIR, sun_dir), -1.0, 1.0));
	vec3 haze = vec3(0.71, 0.49, 0.34);
	vec3 upper = vec3(0.12, 0.26, 0.41);
	vec3 color = mix(haze, upper, 1.0 - exp(-y*6.2));
	color += vec3(0.64, 0.31, 0.10) * exp(-angle*5.4);
	color += vec3(1.0, 0.67, 0.28) * (1.0-smoothstep(0.015, 0.021, angle));
	vec2 p = EYEDIR.xz / (max(y, 0.012) + 0.035) * 0.65 + vec2(1.7, 9.2);
	float mass = clouds(p);
	float cover = smoothstep(0.37, 0.64, mass)*smoothstep(0.015, 0.12, y);
	float rim = clamp((clouds(p + vec2(0.09, -0.13)) - mass)*8.0 + 0.25, 0.0, 1.0);
	vec3 shadow = mix(vec3(0.23, 0.29, 0.35), vec3(0.075, 0.13, 0.20), smoothstep(0.05, 0.43, y));
	vec3 edge = vec3(0.76, 0.46, 0.27) * rim * exp(-angle*2.3);
	COLOR = mix(color, shadow + edge, cover);
}
