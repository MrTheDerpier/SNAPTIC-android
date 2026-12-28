// Theora encoder/decoder pair whose link can be cut, which is what datamoshing
// is: the encoder keeps tracking live video while the decoder misses packets,
// so later motion vectors and residuals land on a stale picture.
// Behaviour follows the original theora_mosh.dll. No Godot dependency.
#pragma once

#include <theora/theoradec.h>
#include <theora/theoraenc.h>

#include <cstddef>
#include <cstdint>
#include <vector>

class MoshCodec {
public:
	static constexpr int MAX_CHANNELS = 4;
	static constexpr int MAX_SIZE = 8192;

	MoshCodec() = default;
	~MoshCodec() { close(); }
	MoshCodec(const MoshCodec &) = delete;
	MoshCodec &operator=(const MoshCodec &) = delete;

	bool open(int p_width, int p_height, int p_quality);
	void close();
	bool is_open() const { return enc != nullptr && dec != nullptr; }

	void set_frozen(bool p_frozen) { frozen = p_frozen; }
	bool is_frozen() const { return frozen; }
	// The next push is coded as a clean keyframe and shown even while frozen.
	void resync() { resync_pending = true; }
	// Scales the motion vectors of blocks masked with p_channel, 1 to MAX_CHANNELS.
	bool set_strength(int p_channel, float p_mv_scale);

	size_t frame_bytes() const { return size_t(width) * size_t(height) * 4; }

	// Both buffers hold frame_bytes() of RGBA8; input alpha is the mask channel.
	// Returns false, leaving r_rgba alone, when this frame shows nothing new.
	bool push(const uint8_t *p_rgba, uint8_t *r_rgba);

	// What the last push did, for tests.
	bool last_keyframe = false;
	bool last_decoded = false;

private:
	void convert_input(const uint8_t *p_rgba);
	bool set_keyframe_interval(uint32_t p_frames);

	th_enc_ctx *enc = nullptr;
	th_dec_ctx *dec = nullptr;
	int width = 0;
	int height = 0;
	int frame_width = 0;
	int frame_height = 0;
	std::vector<uint8_t> planes[3];
	std::vector<uint8_t> mask;
	std::vector<uint16_t> votes;
	float mv_scale[MAX_CHANNELS] = { 1.0f, 1.0f, 1.0f, 1.0f };
	bool frozen = false;
	bool resync_pending = false;
	bool have_decoded = false;
};
