#include "theora_mosh.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

void TheoraMosh::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "width", "height", "quality"), &TheoraMosh::open);
	ClassDB::bind_method(D_METHOD("close"), &TheoraMosh::close);
	ClassDB::bind_method(D_METHOD("is_open"), &TheoraMosh::is_open);
	ClassDB::bind_method(D_METHOD("push", "rgba"), &TheoraMosh::push);
	ClassDB::bind_method(D_METHOD("set_frozen", "frozen"), &TheoraMosh::set_frozen);
	ClassDB::bind_method(D_METHOD("is_frozen"), &TheoraMosh::is_frozen);
	ClassDB::bind_method(D_METHOD("resync"), &TheoraMosh::resync);
	ClassDB::bind_method(D_METHOD("set_strength", "channel", "mv_scale"), &TheoraMosh::set_strength);
}

bool TheoraMosh::open(int p_width, int p_height, int p_quality) {
	size_error_shown = false;
	ERR_FAIL_COND_V_MSG(p_width < 1 || p_height < 1 || p_width > MoshCodec::MAX_SIZE || p_height > MoshCodec::MAX_SIZE,
			false, "TheoraMosh: bad size");
	return codec.open(p_width, p_height, p_quality);
}

void TheoraMosh::close() {
	codec.close();
}

bool TheoraMosh::is_open() const {
	return codec.is_open();
}

PackedByteArray TheoraMosh::push(const PackedByteArray &p_rgba) {
	PackedByteArray out;
	ERR_FAIL_COND_V_MSG(!codec.is_open(), out, "TheoraMosh: push() before open()");
	const int64_t expected = int64_t(codec.frame_bytes());
	if (p_rgba.size() != expected) {
		// Once per stream, this runs every frame.
		if (!size_error_shown) {
			size_error_shown = true;
			ERR_PRINT("TheoraMosh: expected " + String::num_int64(expected) + " bytes, got " + String::num_int64(p_rgba.size()));
		}
		return out;
	}
	out.resize(expected);
	ERR_FAIL_COND_V(out.size() != expected, PackedByteArray());
	if (!codec.push(p_rgba.ptr(), out.ptrw())) {
		return PackedByteArray();
	}
	return out;
}

void TheoraMosh::set_frozen(bool p_frozen) {
	codec.set_frozen(p_frozen);
}

bool TheoraMosh::is_frozen() const {
	return codec.is_frozen();
}

void TheoraMosh::resync() {
	codec.resync();
}

void TheoraMosh::set_strength(int p_channel, float p_mv_scale) {
	ERR_FAIL_COND_MSG(!codec.set_strength(p_channel, p_mv_scale), "TheoraMosh: channel is 1-4");
}

static void initialize_theora_mosh(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(TheoraMosh);
	}
}

static void uninitialize_theora_mosh(ModuleInitializationLevel p_level) {}

extern "C" GDExtensionBool GDE_EXPORT theora_mosh_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_theora_mosh);
	init_obj.register_terminator(uninitialize_theora_mosh);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
