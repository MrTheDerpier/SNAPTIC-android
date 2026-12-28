#include "mosh_codec.h"

#include <algorithm>
#include <cstring>

namespace {

// Effectively never. The first frame and resyncs are the intended keyframes;
// the encoder may still pick one itself on a hard cut.
constexpr uint32_t KEYFRAME_NEVER = 0x40000000;

inline uint8_t clamp_u8(int p_value) {
	return uint8_t(std::clamp(p_value, 0, 255));
}

} // namespace

bool MoshCodec::open(int p_width, int p_height, int p_quality) {
	close();
	if (p_width < 1 || p_height < 1 || p_width > MAX_SIZE || p_height > MAX_SIZE) {
		return false;
	}
	width = p_width;
	height = p_height;
	frame_width = (width + 15) & ~15;
	frame_height = (height + 15) & ~15;

	th_info info;
	th_info_init(&info);
	info.frame_width = frame_width;
	info.frame_height = frame_height;
	info.pic_width = width;
	info.pic_height = height;
	info.pic_x = 0;
	info.pic_y = 0;
	info.fps_numerator = 60;
	info.fps_denominator = 1;
	info.aspect_numerator = 1;
	info.aspect_denominator = 1;
	info.colorspace = TH_CS_UNSPECIFIED;
	info.pixel_fmt = TH_PF_420;
	info.target_bitrate = 0;
	info.quality = std::clamp(p_quality, 0, 63);
	info.keyframe_granule_shift = 30;
	enc = th_encode_alloc(&info);
	th_info_clear(&info);
	if (enc == nullptr) {
		close();
		return false;
	}

	// One below the maximum: the top level drops motion search altogether, and
	// without motion vectors there is nothing to smear with.
	int speed = 0;
	if (th_encode_ctl(enc, TH_ENCCTL_GET_SPLEVEL_MAX, &speed, sizeof(speed)) == 0) {
		speed = std::max(speed - 1, 0);
		th_encode_ctl(enc, TH_ENCCTL_SET_SPLEVEL, &speed, sizeof(speed));
	}
	set_keyframe_interval(KEYFRAME_NEVER);

	// Hand the stream headers straight to the decoder.
	th_info dec_info;
	th_info_init(&dec_info);
	th_comment enc_comment;
	th_comment_init(&enc_comment);
	th_comment dec_comment;
	th_comment_init(&dec_comment);
	th_setup_info *setup = nullptr;
	ogg_packet packet;
	int headers = 0;
	while (th_encode_flushheader(enc, &enc_comment, &packet) > 0) {
		if (th_decode_headerin(&dec_info, &dec_comment, &setup, &packet) <= 0) {
			break;
		}
		headers++;
	}
	if (headers == 3) {
		dec = th_decode_alloc(&dec_info, setup);
	}
	th_setup_free(setup);
	th_comment_clear(&enc_comment);
	th_comment_clear(&dec_comment);
	th_info_clear(&dec_info);
	if (dec == nullptr) {
		close();
		return false;
	}

	const size_t luma = size_t(frame_width) * size_t(frame_height);
	planes[0].assign(luma, 128);
	planes[1].assign(luma / 4, 128);
	planes[2].assign(luma / 4, 128);
	mask.assign(luma / 64, 0);
	votes.assign(size_t(frame_width / 8) * MAX_CHANNELS, 0);

	th_mosh_mv_scale mosh;
	mosh.mask = mask.data();
	mosh.scales = mv_scale;
	mosh.nscales = MAX_CHANNELS;
	if (th_decode_ctl(dec, TH_DECCTL_SET_MOSH_MV_SCALE, &mosh, sizeof(mosh)) != 0) {
		close();
		return false;
	}
	return true;
}

void MoshCodec::close() {
	if (enc != nullptr) {
		th_encode_free(enc);
		enc = nullptr;
	}
	if (dec != nullptr) {
		th_decode_free(dec);
		dec = nullptr;
	}
	width = height = frame_width = frame_height = 0;
	std::fill(std::begin(mv_scale), std::end(mv_scale), 1.0f);
	frozen = resync_pending = have_decoded = false;
	last_keyframe = last_decoded = false;
}

bool MoshCodec::set_strength(int p_channel, float p_mv_scale) {
	if (p_channel < 1 || p_channel > MAX_CHANNELS) {
		return false;
	}
	mv_scale[p_channel - 1] = p_mv_scale;
	return true;
}

bool MoshCodec::set_keyframe_interval(uint32_t p_frames) {
	ogg_uint32_t frames = p_frames;
	return th_encode_ctl(enc, TH_ENCCTL_SET_KEYFRAME_FREQUENCY_FORCE, &frames, sizeof(frames)) == 0;
}

void MoshCodec::convert_input(const uint8_t *p_rgba) {
	const int blocks = frame_width / 8;
	std::fill(mask.begin(), mask.end(), uint8_t(0));

	for (int y = 0; y < height; y++) {
		const uint8_t *in = p_rgba + size_t(y) * size_t(width) * 4;
		uint8_t *out = planes[0].data() + size_t(y) * size_t(frame_width);
		for (int x = 0; x < width; x++) {
			out[x] = uint8_t((77 * in[x * 4] + 150 * in[x * 4 + 1] + 29 * in[x * 4 + 2] + 128) >> 8);
		}
		for (int x = 0; x < width; x++) {
			const int channel = in[x * 4 + 3];
			if (channel >= 1 && channel <= MAX_CHANNELS) {
				votes[size_t(x >> 3) * MAX_CHANNELS + size_t(channel - 1)]++;
			}
		}
		// A block belongs to whichever channel covers most of it.
		if ((y & 7) == 7 || y == height - 1) {
			uint8_t *row = mask.data() + size_t(y >> 3) * size_t(blocks);
			for (int b = 0; b < blocks; b++) {
				const uint16_t *v = &votes[size_t(b) * MAX_CHANNELS];
				uint16_t best = 0;
				for (int c = 0; c < MAX_CHANNELS; c++) {
					if (v[c] > best) {
						best = v[c];
						row[b] = uint8_t(c + 1);
					}
				}
			}
			std::fill(votes.begin(), votes.end(), uint16_t(0));
		}
	}

	const int chroma_stride = frame_width / 2;
	for (int cy = 0; cy < (height + 1) / 2; cy++) {
		const uint8_t *top = p_rgba + size_t(cy * 2) * size_t(width) * 4;
		const uint8_t *bottom = p_rgba + size_t(std::min(cy * 2 + 1, height - 1)) * size_t(width) * 4;
		uint8_t *cb = planes[1].data() + size_t(cy) * size_t(chroma_stride);
		uint8_t *cr = planes[2].data() + size_t(cy) * size_t(chroma_stride);
		for (int cx = 0; cx < (width + 1) / 2; cx++) {
			const int left = cx * 2 * 4;
			const int right = std::min(cx * 2 + 1, width - 1) * 4;
			const int r = top[left] + top[right] + bottom[left] + bottom[right];
			const int g = top[left + 1] + top[right + 1] + bottom[left + 1] + bottom[right + 1];
			const int b = top[left + 2] + top[right + 2] + bottom[left + 2] + bottom[right + 2];
			cb[cx] = clamp_u8((((b + 4) * 128 - 85 * g - 43 * r) >> 10) + 128);
			cr[cx] = clamp_u8((((r + 4) * 128 - 107 * g - 21 * b) >> 10) + 128);
		}
	}
}

bool MoshCodec::push(const uint8_t *p_rgba, uint8_t *r_rgba) {
	last_keyframe = last_decoded = false;
	if (!is_open() || p_rgba == nullptr || r_rgba == nullptr) {
		return false;
	}
	const bool resyncing = resync_pending;
	resync_pending = false;
	const bool want_clean = resyncing || !have_decoded;

	convert_input(p_rgba);
	th_ycbcr_buffer in;
	for (int p = 0; p < 3; p++) {
		const int shift = p == 0 ? 0 : 1;
		in[p].width = frame_width >> shift;
		in[p].height = frame_height >> shift;
		in[p].stride = frame_width >> shift;
		in[p].data = planes[p].data();
	}

	if (want_clean) {
		set_keyframe_interval(1);
	}
	const int encoded = th_encode_ycbcr_in(enc, in);
	if (want_clean) {
		set_keyframe_interval(KEYFRAME_NEVER);
	}
	if (encoded != 0) {
		resync_pending = resyncing;
		return false;
	}

	ogg_packet packet;
	if (th_encode_packetout(enc, 0, &packet) <= 0 || packet.bytes <= 0) {
		return false; // Dropped or duplicate frame, nothing changed.
	}
	last_keyframe = th_packet_iskeyframe(&packet) > 0;
	// Frozen: the decoder misses everything except a picture it was asked for.
	if (frozen && !(want_clean && last_keyframe)) {
		return false;
	}
	if (th_decode_packetin(dec, &packet, nullptr) != 0) {
		return false;
	}
	th_ycbcr_buffer out;
	if (th_decode_ycbcr_out(dec, out) != 0) {
		return false;
	}
	have_decoded = true;
	last_decoded = true;

	for (int y = 0; y < height; y++) {
		const uint8_t *luma = out[0].data + ptrdiff_t(y) * out[0].stride;
		const uint8_t *cb = out[1].data + ptrdiff_t(y >> 1) * out[1].stride;
		const uint8_t *cr = out[2].data + ptrdiff_t(y >> 1) * out[2].stride;
		uint8_t *px = r_rgba + size_t(y) * size_t(width) * 4;
		for (int x = 0; x < width; x++, px += 4) {
			const int l = (luma[x] << 8) + 128;
			const int u = cb[x >> 1] - 128;
			const int v = cr[x >> 1] - 128;
			px[0] = clamp_u8((l + 359 * v) >> 8);
			px[1] = clamp_u8((l - 88 * u - 183 * v) >> 8);
			px[2] = clamp_u8((l + 454 * u) >> 8);
			px[3] = 255;
		}
	}
	return true;
}
