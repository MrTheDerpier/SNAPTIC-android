#pragma once

#include "mosh_codec.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

namespace godot {

class TheoraMosh : public RefCounted {
	GDCLASS(TheoraMosh, RefCounted)

	MoshCodec codec;
	bool size_error_shown = false;

protected:
	static void _bind_methods();

public:
	bool open(int p_width, int p_height, int p_quality);
	void close();
	bool is_open() const;
	PackedByteArray push(const PackedByteArray &p_rgba);
	void set_frozen(bool p_frozen);
	bool is_frozen() const;
	void resync();
	void set_strength(int p_channel, float p_mv_scale);
};

} // namespace godot
