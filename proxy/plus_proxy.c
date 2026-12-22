// defilade-translation-performance の入口。ゲームが読み込む GodotSteam の DLL の代わりに置き、
//   1. 本物の DLL（隣の libgodotsteam.orig.dll）を読んで、そのまま仕事をさせる
//   2. SCENE 段のあとで、ゲームの設定に autoload を1つ足す:  DefiladePlus = *<ゲーム>/plus/plus.gd
// それだけをする。plus.gd が無ければ 1 だけ（MOD なしと同じ）。
// 使っているのは Godot が公開している GDExtension の C の約束ごとだけで、型は必要な分をここに書いた。
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>

typedef uint8_t GBool;
typedef void (*Fn)(void);
typedef Fn (*GetProc)(const char *name);
typedef struct {
	int32_t minimum_level;                       // 0 core, 1 servers, 2 scene, 3 editor
	void *userdata;
	void (*initialize)(void *userdata, int32_t level);
	void (*deinitialize)(void *userdata, int32_t level);
} Initialization;
typedef GBool (*Entry)(GetProc get_proc, void *library, Initialization *out);

// Variant は 24 バイト（倍精度版で 40）、String / StringName / Object* は 8 バイト
typedef struct { uint64_t b[8]; } Variant;
typedef struct { int32_t error, argument, expected; } CallError;
enum { T_STRING = 4, T_OBJECT = 24, T_STRING_NAME = 21, LEVEL_SCENE = 2 };
typedef void (*FromType)(void *variant, void *value);
typedef void (*Destroy)(void *value);

static HMODULE self_dll;
static GetProc gp;
static void (*real_init)(void *, int32_t);
static wchar_t dir_w[MAX_PATH * 2];

static void note(const char *text) {             // うまくいかなかったときだけ <ゲーム>/plus/proxy.log に書く
	wchar_t p[MAX_PATH * 2 + 32];
	lstrcpyW(p, dir_w);
	lstrcatW(p, L"plus\\proxy.log");
	HANDLE f = CreateFileW(p, FILE_APPEND_DATA, FILE_SHARE_READ, NULL, OPEN_ALWAYS, 0, NULL);
	if (f == INVALID_HANDLE_VALUE) return;
	DWORD n;
	WriteFile(f, text, (DWORD)lstrlenA(text), &n, NULL);
	WriteFile(f, "\r\n", 2, &n, NULL);
	CloseHandle(f);
}

static void add_autoload(void) {
	wchar_t script[MAX_PATH * 2 + 32];
	lstrcpyW(script, dir_w);
	lstrcatW(script, L"plus\\plus.gd");
	if (GetFileAttributesW(script) == INVALID_FILE_ATTRIBUTES) {   // 自動更新の入れ替えが途中で止まって plus が無い・半端なら、.dtp_old に残る前の版を戻す
		wchar_t a[MAX_PATH * 2 + 64], b[MAX_PATH * 2 + 64];
		lstrcpyW(a, dir_w); lstrcatW(a, L".dtp_old\\plus\\plus.gd");
		if (GetFileAttributesW(a) != INVALID_FILE_ATTRIBUTES) {
			lstrcpyW(a, dir_w); lstrcatW(a, L"plus");
			if (GetFileAttributesW(a) != INVALID_FILE_ATTRIBUTES) {   // plus.gd の無い半端な plus は .dtp_bad_plus_<時刻> へよける
				lstrcpyW(b, dir_w); lstrcatW(b, L".dtp_bad_plus_");
				wchar_t num[12], *e = b + lstrlenW(b); int k = 0; DWORD t = GetTickCount();
				do num[k++] = (wchar_t)(L'0' + t % 10); while (t /= 10);
				while (k) *e++ = num[--k];
				*e = 0;
				MoveFileExW(a, b, 0);
			}
			static const wchar_t *const dirs[2] = {L"plus", L"lite"};
			for (int i = 0; i < 2; i++) {
				lstrcpyW(a, dir_w); lstrcatW(a, dirs[i]);
				lstrcpyW(b, dir_w); lstrcatW(b, L".dtp_old\\"); lstrcatW(b, dirs[i]);
				if (GetFileAttributesW(a) == INVALID_FILE_ATTRIBUTES && GetFileAttributesW(b) != INVALID_FILE_ATTRIBUTES && MoveFileExW(b, a, 0))
					note(i ? "restored lite from .dtp_old" : "restored plus from .dtp_old");
			}
		}
	}
	if (GetFileAttributesW(script) == INVALID_FILE_ATTRIBUTES) return;
	for (wchar_t *c = script; *c; c++) if (*c == L'\\') *c = L'/';
	char path[MAX_PATH * 6 + 64];
	path[0] = '*';                               // * = シングルトンとして置く autoload
	if (!WideCharToMultiByte(CP_UTF8, 0, script, -1, path + 1, (int)sizeof(path) - 1, NULL, NULL)) { note("path"); return; }

	void *(*singleton)(const void *) = (void *(*)(const void *))gp("global_get_singleton");
	void (*new_string)(void *, const char *) = (void (*)(void *, const char *))gp("string_new_with_utf8_chars");
	void (*new_name)(void *, const char *) = (void (*)(void *, const char *))gp("string_name_new_with_utf8_chars");
	FromType (*from_type)(int32_t) = (FromType (*)(int32_t))gp("get_variant_from_type_constructor");
	Destroy (*destructor)(int32_t) = (Destroy (*)(int32_t))gp("variant_get_ptr_destructor");
	void (*call)(void *, const void *, const void *const *, int64_t, void *, CallError *) =
		(void (*)(void *, const void *, const void *const *, int64_t, void *, CallError *))gp("variant_call");
	void (*destroy)(void *) = (void (*)(void *))gp("variant_destroy");
	if (!singleton || !new_string || !new_name || !from_type || !destructor || !call || !destroy) { note("the engine lacks a needed function"); return; }

	uint64_t n_settings = 0, n_method = 0, s_key = 0, s_value = 0;
	new_name(&n_settings, "ProjectSettings");
	new_name(&n_method, "set_setting");
	new_string(&s_key, "autoload/DefiladePlus");
	new_string(&s_value, path);
	void *settings = singleton(&n_settings);
	if (settings) {
		Variant v_self = {0}, v_key = {0}, v_value = {0}, v_ret = {0};
		CallError err = {0};
		from_type(T_OBJECT)(&v_self, &settings);
		from_type(T_STRING)(&v_key, &s_key);
		from_type(T_STRING)(&v_value, &s_value);
		const void *args[2] = {&v_key, &v_value};
		call(&v_self, &n_method, args, 2, &v_ret, &err);
		if (err.error) note("set_setting was refused");
		destroy(&v_ret); destroy(&v_value); destroy(&v_key); destroy(&v_self);
	} else note("no ProjectSettings");
	destructor(T_STRING)(&s_value);
	destructor(T_STRING)(&s_key);
	destructor(T_STRING_NAME)(&n_method);
	destructor(T_STRING_NAME)(&n_settings);
}

static void on_init(void *userdata, int32_t level) {
	if (real_init) real_init(userdata, level);   // 先に本物
	if (level == LEVEL_SCENE) add_autoload();
}

__declspec(dllexport) GBool godotsteam_init(GetProc get_proc, void *library, Initialization *out) {
	gp = get_proc;
	DWORD n = GetModuleFileNameW(self_dll, dir_w, MAX_PATH * 2);
	if (n == 0 || n >= MAX_PATH * 2) return 0;
	while (n > 0 && dir_w[n - 1] != L'\\' && dir_w[n - 1] != L'/') n--;
	dir_w[n] = 0;
	wchar_t real[MAX_PATH * 2 + 32];
	lstrcpyW(real, dir_w);
	lstrcatW(real, L"libgodotsteam.orig.dll");
	HMODULE m = LoadLibraryExW(real, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
	Entry entry = m ? (Entry)(void *)GetProcAddress(m, "godotsteam_init") : NULL;
	if (!entry) { note("libgodotsteam.orig.dll could not be loaded"); return 0; }
	if (!entry(get_proc, library, out)) return 0;
	real_init = out->initialize;
	out->initialize = on_init;
	return 1;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD why, LPVOID reserved) {
	(void)reserved;
	if (why == DLL_PROCESS_ATTACH) { self_dll = inst; DisableThreadLibraryCalls(inst); }
	return TRUE;
}
