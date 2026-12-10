#include "windows_secret_store.h"

#include <windows.h>
#include <dpapi.h>

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace {

const char SCOPE_ENTROPY[] = "OpenDesktopPet.SecretStore.v1";
BYTE empty_input = 0;

DATA_BLOB blob_of(const PackedByteArray &p_bytes) {
	DATA_BLOB blob;
	blob.cbData = static_cast<DWORD>(p_bytes.size());
	blob.pbData = p_bytes.is_empty() ? &empty_input : const_cast<BYTE *>(p_bytes.ptr());
	return blob;
}

DATA_BLOB scope_entropy() {
	DATA_BLOB blob;
	blob.cbData = static_cast<DWORD>(sizeof(SCOPE_ENTROPY) - 1);
	blob.pbData = reinterpret_cast<BYTE *>(const_cast<char *>(SCOPE_ENTROPY));
	return blob;
}

PackedByteArray take_output(DATA_BLOB &p_output) {
	PackedByteArray result;
	result.resize(p_output.cbData);
	if (p_output.cbData > 0) {
		memcpy(result.ptrw(), p_output.pbData, p_output.cbData);
		SecureZeroMemory(p_output.pbData, p_output.cbData);
	}
	LocalFree(p_output.pbData);
	return result;
}

String windows_error(const char *p_call) {
	return String(p_call) + " failed with Windows error " + String::num_int64(GetLastError()) + ".";
}

}

void WindowsSecretStore::_bind_methods() {
	ClassDB::bind_method(D_METHOD("protect", "plain"), &WindowsSecretStore::protect);
	ClassDB::bind_method(D_METHOD("unprotect", "sealed"), &WindowsSecretStore::unprotect);
	ClassDB::bind_method(D_METHOD("get_last_error"), &WindowsSecretStore::get_last_error);
}

PackedByteArray WindowsSecretStore::protect(const PackedByteArray &p_plain) {
	last_error = "";
	DATA_BLOB input = blob_of(p_plain);
	DATA_BLOB entropy = scope_entropy();
	DATA_BLOB output = {};
	if (!CryptProtectData(&input, nullptr, &entropy, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)) {
		last_error = windows_error("CryptProtectData");
		return PackedByteArray();
	}
	return take_output(output);
}

PackedByteArray WindowsSecretStore::unprotect(const PackedByteArray &p_sealed) {
	last_error = "";
	if (p_sealed.is_empty()) {
		last_error = "There is no protected data to read.";
		return PackedByteArray();
	}
	DATA_BLOB input = blob_of(p_sealed);
	DATA_BLOB entropy = scope_entropy();
	DATA_BLOB output = {};
	if (!CryptUnprotectData(&input, nullptr, &entropy, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)) {
		last_error = windows_error("CryptUnprotectData");
		return PackedByteArray();
	}
	return take_output(output);
}

String WindowsSecretStore::get_last_error() const {
	return last_error;
}
