// Native test of the codec core: teleport while frozen, release, smear, heal.
#include "mosh_codec.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>

using Frame = std::vector<uint8_t>;

static int failures = 0;
#define CHECK(cond, ...)                              \
	do {                                              \
		const bool ok_ = (cond);                      \
		printf("%s  ", ok_ ? "ok  " : "FAIL");        \
		printf(__VA_ARGS__);                          \
		printf("\n");                                 \
		failures += !ok_;                             \
	} while (0)

static uint32_t hash2(int x, int y, uint32_t seed) {
	uint32_t h = uint32_t(x) * 374761393u + uint32_t(y) * 668265263u + seed * 2246822519u;
	h = (h ^ (h >> 13)) * 1274126177u;
	return h ^ (h >> 16);
}

// Blocky textured world seen by a camera at (cam_x, cam_y). Each scene has its
// own layout and tint, so a scene change is a full cut.
static void draw(Frame &f, int w, int h, int scene, double cam_x, double cam_y, int mask = 0) {
	f.resize(size_t(w) * size_t(h) * 4);
	for (int y = 0; y < h; y++) {
		for (int x = 0; x < w; x++) {
			const int wx = int(std::floor(x + cam_x)) + 100000;
			const int wy = int(std::floor(y + cam_y)) + 100000;
			const uint32_t big = hash2(wx / 24, wy / 24, uint32_t(scene) + 1);
			const uint32_t small = hash2(wx / 3, wy / 3, uint32_t(scene) + 77);
			const int n = int(small & 31);
			uint8_t *p = &f[(size_t(y) * size_t(w) + size_t(x)) * 4];
			p[0] = uint8_t(std::min(255u, (big & 127) + n + (scene == 0 ? 90 : 0)));
			p[1] = uint8_t(std::min(255u, ((big >> 8) & 127) + n + 20));
			p[2] = uint8_t(std::min(255u, ((big >> 16) & 127) + n + (scene == 0 ? 0 : 90)));
			p[3] = uint8_t(mask);
		}
	}
}

// Same sampling as TheoraMoshEffect.mean_error.
static double gd_error(const Frame &a, const Frame &b, int w, int h) {
	long total = 0, count = 0;
	for (int y = 0; y < h; y += 16) {
		for (int x = 0; x < w; x += 16) {
			const size_t i = (size_t(y) * size_t(w) + size_t(x)) * 4;
			for (int c = 0; c < 3; c++) {
				total += std::abs(int(a[i + c]) - int(b[i + c]));
			}
			count += 3;
		}
	}
	return double(total) / double(count);
}

static double error_rows(const Frame &a, const Frame &b, int w, int y0, int y1) {
	double total = 0;
	for (int y = y0; y < y1; y++) {
		for (int x = 0; x < w; x++) {
			const size_t i = (size_t(y) * size_t(w) + size_t(x)) * 4;
			for (int c = 0; c < 3; c++) {
				total += std::abs(int(a[i + c]) - int(b[i + c]));
			}
		}
	}
	return total / (double(w) * (y1 - y0) * 3);
}

static void save(const std::string &dir, const char *name, const Frame &f, int w, int h) {
	if (dir.empty()) {
		return;
	}
	FILE *o = fopen((dir + "/" + name + ".ppm").c_str(), "wb");
	if (!o) {
		return;
	}
	fprintf(o, "P6\n%d %d\n255\n", w, h);
	for (size_t i = 0; i < f.size(); i += 4) {
		fwrite(&f[i], 1, 3, o);
	}
	fclose(o);
}

static void teleport(int w, int h, int quality, bool moving, const std::string &dir) {
	printf("\n-- %dx%d q%d, %s camera after the cut\n", w, h, quality, moving ? "moving" : "still");
	MoshCodec c;
	CHECK(c.open(w, h, quality), "open");
	Frame src, out(size_t(w) * size_t(h) * 4), clean;
	double cam = 0;
	for (int i = 0; i < 20; i++, cam += 2) {
		draw(src, w, h, 0, cam, cam * 0.25);
		c.push(src.data(), out.data());
	}
	CHECK(error_rows(src, out, w, 0, h) < 12, "normal playback tracks live, error %.2f", error_rows(src, out, w, 0, h));
	CHECK(error_rows(src, out, w, h - 8, h) < 14, "last rows are right too (padding), error %.2f", error_rows(src, out, w, h - 8, h));

	c.set_frozen(true);
	c.resync();
	draw(src, w, h, 0, cam, cam * 0.25);
	const bool shown = c.push(src.data(), out.data());
	CHECK(shown && c.last_keyframe, "capture shows one clean keyframe, error %.2f", error_rows(src, out, w, 0, h));
	clean = out;

	int leaked = 0, cut_keys = 0;
	for (int i = 0; i < 12; i++, cam += 3) { // 0.2 s hold, the cut is inside it.
		draw(src, w, h, 1, cam, cam * 0.3);
		leaked += c.push(src.data(), out.data());
		cut_keys += c.last_keyframe;
	}
	CHECK(leaked == 0 && out == clean, "nothing gets out while frozen (encoder chose %d keyframes)", cut_keys);

	c.set_frozen(false);
	int natural_keys = 0, decoded = 0;
	double first = -1, half = -1, one = -1;
	for (int i = 0; i < 600; i++) {
		if (moving) {
			cam += 3;
		}
		draw(src, w, h, 1, cam, cam * 0.3);
		decoded += c.push(src.data(), out.data());
		natural_keys += c.last_keyframe;
		const double e = error_rows(src, out, w, 0, h);
		if (i == 0) {
			first = e;
			CHECK(e > 20, "first released frame is not live, error %.2f", e);
			save(dir, "1_release", out, w, h);
		}
		if (i == 29) {
			half = e;
			save(dir, "2_half_second", out, w, h);
			save(dir, "2_half_second_live", src, w, h);
		}
		if (i == 59) {
			one = e;
		}
	}
	const double last = error_rows(src, out, w, 0, h);
	printf("      error: release %.1f, 0.5s %.1f, 1s %.1f, 10s %.1f (gd mean_error %.1f), decoded %d/600, keyframes %d\n",
			first, half, one, last, gd_error(src, out, w, h), decoded, natural_keys);
	if (moving) {
		CHECK(last < first * 0.5, "smear heals under motion");
	}
	c.resync();
	c.push(src.data(), out.data());
	CHECK(error_rows(src, out, w, 0, h) < 12, "resync is clean again, error %.2f", error_rows(src, out, w, 0, h));
}

static void strengths() {
	printf("\n-- strength channels\n");
	const int w = 288, h = 216;
	double err[3];
	for (int mode = 0; mode < 3; mode++) { // Unmasked, scale 1, scale 3.
		MoshCodec c;
		c.open(w, h, 40);
		c.set_strength(2, mode == 2 ? 3.0f : 1.0f);
		Frame src, out(size_t(w) * h * 4);
		for (int i = 0; i < 30; i++) {
			draw(src, w, h, 0, i * 2, 0, mode == 0 ? 0 : 2);
			c.push(src.data(), out.data());
		}
		err[mode] = error_rows(src, out, w, 0, h);
	}
	CHECK(err[0] == err[1], "scale 1 changes nothing, error %.2f and %.2f", err[0], err[1]);
	CHECK(err[2] > err[0] + 5, "scale 3 moshes masked blocks, error %.2f", err[2]);
}

static void robustness() {
	printf("\n-- robustness\n");
	uint8_t byte[4] = {};
	{
		MoshCodec c;
		c.resync();
		c.set_frozen(true);
		CHECK(!c.push(byte, byte), "push before open");
		CHECK(!c.open(0, 16, 40) && !c.open(16, -1, 40) && !c.open(8193, 16, 40), "bad sizes refused");
		CHECK(!c.set_strength(0, 1) && !c.set_strength(5, 1), "bad channels refused");
		CHECK(c.open(64, 64, 999) && c.open(64, 64, -5), "quality clamps, reopen works");
		CHECK(!c.push(nullptr, byte), "null input");
		c.close();
		c.close();
		CHECK(!c.push(byte, byte), "push after close");
	}
	const int sizes[][2] = { { 1, 1 }, { 16, 16 }, { 17, 33 }, { 287, 215 }, { 288, 216 }, { 432, 324 } };
	for (const auto &s : sizes) {
		MoshCodec c;
		bool ok = c.open(s[0], s[1], 40);
		Frame src, out(size_t(s[0]) * size_t(s[1]) * 4);
		for (int i = 0; ok && i < 40; i++) {
			draw(src, s[0], s[1], i / 10, i * 5, i * 3, i % 7); // Alpha 5 and 6 are out of range.
			c.set_strength(1 + i % 4, i % 3 == 0 ? NAN : i % 3 == 1 ? 1e30f : -1e30f);
			c.set_frozen(i % 9 > 5);
			if (i % 13 == 0) {
				c.resync();
			}
			c.push(src.data(), out.data());
		}
		CHECK(ok, "%dx%d with cuts and wild strengths", s[0], s[1]);
	}
	MoshCodec c;
	c.open(288, 216, 40);
	Frame src, out(size_t(288) * 216 * 4);
	draw(src, 288, 216, 0, 0, 0);
	int shown = 0;
	for (int i = 0; i < 100; i++) {
		shown += c.push(src.data(), out.data());
	}
	CHECK(shown >= 1 && error_rows(src, out, 288, 0, 216) < 12, "100 identical frames, %d returned", shown);
}

static void timing(int w, int h) {
	MoshCodec c;
	c.open(w, h, 40);
	Frame out(size_t(w) * size_t(h) * 4);
	std::vector<Frame> src(120);
	for (int i = 0; i < 120; i++) {
		draw(src[size_t(i)], w, h, 0, i * 3, i);
	}
	std::vector<double> ms;
	for (int i = 0; i < 360; i++) {
		const auto t = std::chrono::steady_clock::now();
		c.push(src[size_t(i % 120)].data(), out.data());
		ms.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t).count());
	}
	double sum = 0;
	for (double m : ms) {
		sum += m;
	}
	std::sort(ms.begin(), ms.end());
	printf("%dx%d: mean %.2f ms, median %.2f, p99 %.2f, max %.2f\n", w, h, sum / double(ms.size()),
			ms[ms.size() / 2], ms[ms.size() * 99 / 100], ms.back());
}

int main(int argc, char **argv) {
	const std::string dir = argc > 1 ? argv[1] : "";
	for (bool moving : { true, false }) {
		teleport(288, 216, 40, moving, "");
		teleport(432, 324, 40, moving, moving ? dir : "");
	}
	strengths();
	robustness();
	printf("\n-- timing\n");
	timing(288, 216);
	timing(432, 324);
	printf("\n%s, %d failures\n", failures ? "FAILED" : "PASSED", failures);
	return failures != 0;
}
