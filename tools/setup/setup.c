/* Centurion Setup: installs the native port for the current user, without administrator rights, and uninstalls it.
 *
 *   Centurion-Setup.exe                  asks, installs into %LOCALAPPDATA%\Programs\Centurion, adds a Start menu and a
 *                                        desktop shortcut and an entry in Settings > Apps, offers to start the game
 *   Uninstall.exe /uninstall             (the copy setup leaves in the game folder; Settings > Apps runs it) asks,
 *                                        removes what setup put there; saved games stay unless the player says otherwise
 *   ... /test DIR [/uninstall]           for the checks: no questions, everything under DIR (app\, Programs\, Desktop\)
 *                                        and the registry entry under HKCU\Software\CenturionSetupTest
 *
 * The files travel inside this exe as RCDATA resources: resource 99 lists their names (UTF-8, one per line) and the
 * files follow as resources 100, 101, ... in the same order (setup.rc is written by tools\build_setup.ps1).
 * Reinstalling over an earlier copy replaces the program files and leaves the saves (N.CSV) alone.
 */
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <objbase.h>
#include <knownfolders.h>
#include <stdio.h>
#include <wchar.h>
#include <stdlib.h>

#ifndef SETUP_VERSION
#define SETUP_VERSION "dev"
#endif

#define TITLE      L"Centurion Setup"
#define APP_NAME   L"Centurion: Defender of Rome (native port)"
#define GAME_EXE   L"centurion.exe"
#define UNINST_EXE L"Uninstall.exe"
#define REG_LIVE   L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\CenturionNativePort"
#define REG_TEST   L"Software\\CenturionSetupTest\\CenturionNativePort"
#define ID_LIST    99
#define ID_FIRST   100
#define MAX_FILES  64
#define PATHN      1024

static wchar_t g_app[PATHN], g_menu_lnk[PATHN], g_desk_lnk[PATHN];
static const wchar_t *g_reg = REG_LIVE;
static int g_quiet;                                   /* /test: no questions, the defaults are taken */
static wchar_t *g_names[MAX_FILES];
static int g_count;

static void say(UINT icon, const wchar_t *fmt, ...) {
    wchar_t buf[2048];
    va_list ap; va_start(ap, fmt); _vsnwprintf(buf, 2047, fmt, ap); va_end(ap); buf[2047] = 0;
    if (g_quiet) { fwprintf(stderr, L"%ls\n", buf); return; }
    MessageBoxW(NULL, buf, TITLE, MB_OK | icon);
}

static int ask(const wchar_t *text, int deflt_yes) {
    if (g_quiet) return deflt_yes;
    return MessageBoxW(NULL, text, TITLE, MB_YESNO | MB_ICONQUESTION | (deflt_yes ? MB_DEFBUTTON1 : MB_DEFBUTTON2)) == IDYES;
}

static const wchar_t *err_text(DWORD e) {
    static wchar_t buf[512];
    if (!FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, e, 0, buf, 511, NULL))
        _snwprintf(buf, 511, L"error %lu", (unsigned long)e);
    return buf;
}

static void join(wchar_t *out, const wchar_t *dir, const wchar_t *name) {
    _snwprintf(out, PATHN - 1, L"%ls\\%ls", dir, name); out[PATHN - 1] = 0;
}

static const void *resource(int id, DWORD *size) {
    HRSRC r = FindResourceW(NULL, MAKEINTRESOURCEW(id), (LPCWSTR)RT_RCDATA);
    if (!r) return NULL;
    HGLOBAL g = LoadResource(NULL, r);
    *size = SizeofResource(NULL, r);
    return g ? LockResource(g) : NULL;
}

/* the payload's file names, from resource 99 */
static int read_list(void) {
    DWORD n;
    const char *p = resource(ID_LIST, &n);
    if (!p) return 0;
    int wn = MultiByteToWideChar(CP_UTF8, 0, p, (int)n, NULL, 0);
    wchar_t *w = calloc((size_t)wn + 1, sizeof *w);
    if (!w) return 0;
    MultiByteToWideChar(CP_UTF8, 0, p, (int)n, w, wn);
    for (wchar_t *ctx, *t = wcstok(w, L"\r\n", &ctx); t && g_count < MAX_FILES; t = wcstok(NULL, L"\r\n", &ctx))
        if (*t) g_names[g_count++] = t;
    return g_count;
}

static int known_folder(REFKNOWNFOLDERID id, const wchar_t *tail, wchar_t *out) {
    PWSTR p = NULL;
    if (FAILED(SHGetKnownFolderPath(id, KF_FLAG_CREATE, NULL, &p))) return 0;
    join(out, p, tail);
    CoTaskMemFree(p);
    return 1;
}

static int make_link(const wchar_t *lnk) {
    wchar_t target[PATHN], dir[PATHN];
    join(target, g_app, GAME_EXE);
    wcscpy(dir, lnk);
    wchar_t *s = wcsrchr(dir, L'\\');
    if (s) { *s = 0; SHCreateDirectoryExW(NULL, dir, NULL); }
    IShellLinkW *sl = NULL;
    IPersistFile *pf = NULL;
    HRESULT hr = CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&sl);
    if (SUCCEEDED(hr)) {
        IShellLinkW_SetPath(sl, target);
        IShellLinkW_SetWorkingDirectory(sl, g_app);
        IShellLinkW_SetIconLocation(sl, target, 0);
        IShellLinkW_SetDescription(sl, APP_NAME);
        hr = IShellLinkW_QueryInterface(sl, &IID_IPersistFile, (void **)&pf);
        if (SUCCEEDED(hr)) { hr = IPersistFile_Save(pf, lnk, TRUE); IPersistFile_Release(pf); }
        IShellLinkW_Release(sl);
    }
    return SUCCEEDED(hr);
}

static void reg_str(HKEY k, const wchar_t *name, const wchar_t *v) {
    RegSetValueExW(k, name, 0, REG_SZ, (const BYTE *)v, (DWORD)((wcslen(v) + 1) * sizeof *v));
}
static void reg_dword(HKEY k, const wchar_t *name, DWORD v) {
    RegSetValueExW(k, name, 0, REG_DWORD, (const BYTE *)&v, sizeof v);
}

static int write_file(const wchar_t *path, const void *data, DWORD size) {
    HANDLE h = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    DWORD done = 0;
    BOOL ok = WriteFile(h, data, size, &done, NULL) && done == size;
    return CloseHandle(h) && ok;
}

static int install(void) {
    if (!read_list()) { say(MB_ICONERROR, L"This setup holds no game files: it was built wrongly."); return 1; }
    wchar_t q[2048];
    _snwprintf(q, 2047, L"Install %ls?\n\nFolder:\n%ls\n\nSetup adds Centurion to the Start menu and the desktop, and to "
               L"Settings > Apps for uninstalling. If Centurion is already there, it is updated and your saved games "
               L"are kept.", APP_NAME, g_app);
    q[2047] = 0;
    if (!ask(q, 1)) return 2;

    int rc = SHCreateDirectoryExW(NULL, g_app, NULL);
    if (rc != ERROR_SUCCESS && rc != ERROR_ALREADY_EXISTS && rc != ERROR_FILE_EXISTS) {
        say(MB_ICONERROR, L"Could not make the folder\n%ls\n\n%ls", g_app, err_text((DWORD)rc));
        return 1;
    }
    unsigned long long total = 0;
    for (int i = 0; i < g_count; i++) {
        DWORD size;
        const void *data = resource(ID_FIRST + i, &size);
        wchar_t path[PATHN];
        join(path, g_app, g_names[i]);
        if (!data || !write_file(path, data, size)) {
            DWORD e = GetLastError();
            say(MB_ICONERROR, L"Could not write\n%ls\n\n%ls\nIf Centurion is running, close it and run setup again.",
                path, data ? err_text(e) : L"the file is missing from this setup.");
            return 1;
        }
        total += size;
    }
    /* the uninstaller: a copy of this exe */
    wchar_t self[PATHN], uninst[PATHN];
    DWORD n = GetModuleFileNameW(NULL, self, PATHN);
    join(uninst, g_app, UNINST_EXE);
    if (n == 0 || n >= PATHN || (lstrcmpiW(self, uninst) != 0 && !CopyFileW(self, uninst, FALSE))) {
        say(MB_ICONERROR, L"Could not write\n%ls\n\n%ls", uninst, err_text(GetLastError()));
        return 1;
    }
    /* the copy carries the setup's "downloaded from the internet" mark: drop it, or Windows warns before uninstalling */
    wchar_t mark[PATHN + 32];
    _snwprintf(mark, PATHN + 31, L"%ls:Zone.Identifier", uninst); mark[PATHN + 31] = 0;
    DeleteFileW(mark);
    WIN32_FILE_ATTRIBUTE_DATA ad;
    if (GetFileAttributesExW(uninst, GetFileExInfoStandard, &ad)) total += ad.nFileSizeLow;
    int links = make_link(g_menu_lnk) + make_link(g_desk_lnk);

    HKEY k;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, g_reg, 0, NULL, 0, KEY_WRITE, NULL, &k, NULL) == ERROR_SUCCESS) {
        wchar_t v[PATHN + 32], exe[PATHN];
        join(exe, g_app, GAME_EXE);
        reg_str(k, L"DisplayName", APP_NAME);
        _snwprintf(v, PATHN + 31, L"%ls,0", exe); v[PATHN + 31] = 0;
        reg_str(k, L"DisplayIcon", v);
        reg_str(k, L"DisplayVersion", L"" SETUP_VERSION);
        reg_str(k, L"InstallLocation", g_app);
        _snwprintf(v, PATHN + 31, L"\"%ls\" /uninstall", uninst); v[PATHN + 31] = 0;
        reg_str(k, L"UninstallString", v);
        reg_dword(k, L"NoModify", 1);
        reg_dword(k, L"NoRepair", 1);
        reg_dword(k, L"EstimatedSize", (DWORD)(total / 1024));
        RegCloseKey(k);
    }
    if (links < 2) say(MB_ICONWARNING, L"Centurion is installed, but a shortcut could not be made.\nThe game is in\n%ls", g_app);
    if (g_quiet) { fwprintf(stderr, L"installed %d files into %ls\n", g_count, g_app); return 0; }
    if (ask(L"Centurion is installed.\n\nStart it now?", 1)) {
        wchar_t exe[PATHN];
        join(exe, g_app, GAME_EXE);
        ShellExecuteW(NULL, L"open", exe, NULL, g_app, SW_SHOWNORMAL);
    }
    return 0;
}

/* a saved game: 0.CSV ... 9.CSV, the names the game writes */
static int is_save(const wchar_t *name) {
    return name[0] >= L'0' && name[0] <= L'9' && !lstrcmpiW(name + 1, L".CSV");
}

static int file_exists(const wchar_t *dir, const wchar_t *name) {
    wchar_t p[PATHN];
    join(p, dir, name);
    return GetFileAttributesW(p) != INVALID_FILE_ATTRIBUTES;
}

static int g_self_delete;   /* uninstall ran from the game folder's Uninstall.exe: delete it once this process ends */

/* Called as this process's very last act: a hidden cmd waits ~2 s, deletes this exe, then the folder if nothing else
   is left in it (the saves keep it). */
static void delete_self_later(void) {
    wchar_t cmd[PATHN * 2 + 128], self[PATHN], sys[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, self, PATHN);
    if (n == 0 || n >= PATHN || !GetSystemDirectoryW(sys, MAX_PATH)) return;
    _snwprintf(cmd, PATHN * 2 + 127, L"\"%ls\\cmd.exe\" /d /c ping -n 3 127.0.0.1 >nul & del /f /q \"%ls\" & rmdir \"%ls\"",
               sys, self, g_app);
    cmd[PATHN * 2 + 127] = 0;
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof si);
    si.cb = sizeof si;
    if (CreateProcessW(NULL, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, sys, &si, &pi)) {
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    }
}

static int uninstall(void) {
    if (!read_list()) { say(MB_ICONERROR, L"This uninstaller holds no file list: it was built wrongly."); return 1; }
    /* the folder setup recorded, so a moved or renamed Uninstall.exe still cleans the right place; taken only when it
       is a full path that really holds this game's Uninstall.exe (never in /test, which names its own folder) */
    HKEY k;
    if (!g_quiet && RegOpenKeyExW(HKEY_CURRENT_USER, g_reg, 0, KEY_READ, &k) == ERROR_SUCCESS) {
        wchar_t v[PATHN]; DWORD sz = sizeof v - sizeof *v, type;
        if (RegQueryValueExW(k, L"InstallLocation", NULL, &type, (BYTE *)v, &sz) == ERROR_SUCCESS && type == REG_SZ) {
            v[sz / sizeof *v] = 0;
            if (v[0] && v[1] == L':' && v[2] == L'\\' && file_exists(v, UNINST_EXE)) wcscpy(g_app, v);
        }
        RegCloseKey(k);
    }
    wchar_t q[2048];
    _snwprintf(q, 2047, L"Remove %ls from this computer?\n\nFolder:\n%ls", APP_NAME, g_app);
    q[2047] = 0;
    if (!ask(q, 1)) return 2;

    /* the game first: Windows refuses to delete a running program, so nothing else is touched while it runs */
    wchar_t path[PATHN];
    join(path, g_app, GAME_EXE);
    if (!DeleteFileW(path)) {
        DWORD e = GetLastError();
        if (e == ERROR_ACCESS_DENIED || e == ERROR_SHARING_VIOLATION) {
            say(MB_ICONWARNING, L"Centurion is still running. Close it and uninstall again.");
            return 1;
        }
        if (e != ERROR_FILE_NOT_FOUND) { say(MB_ICONERROR, L"Could not delete\n%ls\n\n%ls", path, err_text(e)); return 1; }
    }

    /* saved games: N.CSV in the game folder */
    WIN32_FIND_DATAW fd;
    wchar_t pat[PATHN];
    join(pat, g_app, L"?.CSV");
    int saves = 0;
    HANDLE f = FindFirstFileW(pat, &fd);
    if (f != INVALID_HANDLE_VALUE) { do saves += is_save(fd.cFileName); while (FindNextFileW(f, &fd)); FindClose(f); }
    int drop_saves = saves && ask(L"Delete your saved games too?\n\nChoose No to keep them in the game folder, "
                                  L"for a later reinstall.", 0);

    int left = 0;
    for (int i = 0; i < g_count; i++) {
        join(path, g_app, g_names[i]);
        if (!DeleteFileW(path) && GetLastError() != ERROR_FILE_NOT_FOUND) left++;
    }
    if (drop_saves && (f = FindFirstFileW(pat, &fd)) != INVALID_HANDLE_VALUE) {
        do if (is_save(fd.cFileName)) { join(path, g_app, fd.cFileName); DeleteFileW(path); } while (FindNextFileW(f, &fd));
        FindClose(f);
    }
    DeleteFileW(g_menu_lnk);
    DeleteFileW(g_desk_lnk);
    RegDeleteKeyW(HKEY_CURRENT_USER, g_reg);
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL);

    wchar_t self[PATHN], uninst[PATHN];
    DWORD n = GetModuleFileNameW(NULL, self, PATHN);
    join(uninst, g_app, UNINST_EXE);
    if (n && n < PATHN && lstrcmpiW(self, uninst) == 0) g_self_delete = 1;   /* after the last message, in wWinMain */
    else { DeleteFileW(uninst); RemoveDirectoryW(g_app); }

    if (left) say(MB_ICONWARNING, L"Centurion is removed, but %d file(s) could not be deleted from\n%ls", left, g_app);
    else if (saves && !drop_saves) say(MB_ICONINFORMATION, L"Centurion is removed. Your saved games are still in\n%ls", g_app);
    else say(MB_ICONINFORMATION, L"Centurion is removed.");
    return left ? 1 : 0;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR cmdline, int show) {
    (void)inst; (void)prev; (void)cmdline; (void)show;
    int argc;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    int un = 0;
    const wchar_t *test = NULL;
    for (int i = 1; argv && i < argc; i++) {
        if (!lstrcmpiW(argv[i], L"/uninstall")) un = 1;
        else if (!lstrcmpiW(argv[i], L"/test") && i + 1 < argc) test = argv[++i];
    }
    /* Uninstall.exe uninstalls when double-clicked too */
    wchar_t me[PATHN];
    DWORD mn = GetModuleFileNameW(NULL, me, PATHN);
    const wchar_t *base_name = mn && mn < PATHN && wcsrchr(me, L'\\') ? wcsrchr(me, L'\\') + 1 : L"";
    if (!lstrcmpiW(base_name, UNINST_EXE)) un = 1;
    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED))) return 1;
    int ok;
    if (test) {
        g_quiet = 1;
        g_reg = REG_TEST;
        if (AttachConsole(ATTACH_PARENT_PROCESS)) freopen("CONOUT$", "w", stderr);   /* the checks read the messages */
        wchar_t base[PATHN];
        ok = GetFullPathNameW(test, PATHN, base, NULL) > 0;
        join(g_app, base, L"app");
        join(g_menu_lnk, base, L"Programs\\Centurion.lnk");
        join(g_desk_lnk, base, L"Desktop\\Centurion.lnk");
    } else {
        ok = known_folder(&FOLDERID_UserProgramFiles, L"Centurion", g_app)
          && known_folder(&FOLDERID_Programs, L"Centurion.lnk", g_menu_lnk)
          && known_folder(&FOLDERID_Desktop, L"Centurion.lnk", g_desk_lnk);
    }
    int r = ok ? (un ? uninstall() : install()) : (say(MB_ICONERROR, L"Could not find the user folders."), 1);
    CoUninitialize();
    if (g_self_delete) delete_self_later();   /* last: every message box is closed, the process ends right after */
    return r;
}
