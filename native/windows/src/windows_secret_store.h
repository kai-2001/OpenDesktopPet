#ifndef OPEN_DESKTOP_PET_WINDOWS_SECRET_STORE_H
#define OPEN_DESKTOP_PET_WINDOWS_SECRET_STORE_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class WindowsSecretStore : public RefCounted {
	GDCLASS(WindowsSecretStore, RefCounted)

protected:
	static void _bind_methods();

public:
	PackedByteArray protect(const PackedByteArray &p_plain);
	PackedByteArray unprotect(const PackedByteArray &p_sealed);
	String get_last_error() const;

private:
	String last_error;
};

}

#endif
