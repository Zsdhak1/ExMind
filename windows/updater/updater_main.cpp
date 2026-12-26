#include <windows.h>
#include <shellapi.h>
#include <tlhelp32.h>

#include <algorithm>
#include <cstdint>
#include <cwctype>
#include <fstream>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace {

struct UpdaterOptions {
  DWORD old_pid = 0;
  std::wstring source_dir;
  std::wstring target_dir;
  std::wstring target_exe;
  std::wstring cleanup_dir;
  std::wstring log_path;
  bool elevated = false;
  bool no_relaunch = false;
  bool silent_errors = false;
  std::vector<std::wstring> relaunch_args;
};

struct CopyStats {
  uint64_t files_copied = 0;
  uint64_t bytes_copied = 0;
  uint64_t files_renamed_aside = 0;
};

struct RollbackJournal {
  std::wstring backup_root;
  std::vector<std::pair<std::wstring, std::wstring>> moved_files;
  std::vector<std::wstring> created_files;
  std::wstring dst_assets;
  std::wstring bak_assets;
  bool assets_backed_up = false;
};

std::string WideToUtf8(const std::wstring& input) {
  if (input.empty()) return {};
  const int needed = WideCharToMultiByte(
      CP_UTF8, 0, input.data(), static_cast<int>(input.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) return {};
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, input.data(), static_cast<int>(input.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::wstring TrimTrailingSeparators(std::wstring path) {
  while (path.size() > 1 &&
         (path.back() == L'\\' || path.back() == L'/')) {
    if (path.size() == 3 && path[1] == L':') {
      break;
    }
    path.pop_back();
  }
  return path;
}

std::wstring JoinPath(const std::wstring& base, const std::wstring& child) {
  if (base.empty()) return child;
  if (child.empty()) return base;
  std::wstring out = TrimTrailingSeparators(base);
  if (out.back() != L'\\' && out.back() != L'/') {
    out.push_back(L'\\');
  }
  out.append(child);
  return out;
}

std::wstring ParentDirOf(const std::wstring& path) {
  const std::wstring trimmed = TrimTrailingSeparators(path);
  const size_t pos = trimmed.find_last_of(L"\\/");
  if (pos == std::wstring::npos) return {};
  if (pos == 2 && trimmed[1] == L':') {
    return trimmed.substr(0, 3);
  }
  return trimmed.substr(0, pos);
}

std::wstring BaseNameOf(const std::wstring& path) {
  const std::wstring trimmed = TrimTrailingSeparators(path);
  const size_t pos = trimmed.find_last_of(L"\\/");
  if (pos == std::wstring::npos) return trimmed;
  return trimmed.substr(pos + 1);
}

std::wstring NormalizeForCompare(const std::wstring& raw_path) {
  if (raw_path.empty()) return {};
  DWORD len = GetFullPathNameW(raw_path.c_str(), 0, nullptr, nullptr);
  std::wstring full = raw_path;
  if (len > 0) {
    std::wstring buf(len, L'\0');
    DWORD written = GetFullPathNameW(raw_path.c_str(), len, buf.data(), nullptr);
    if (written > 0 && written < len) {
      buf.resize(written);
      full = std::move(buf);
    }
  }
  full = TrimTrailingSeparators(full);
  std::transform(full.begin(), full.end(), full.begin(),
                 [](wchar_t c) { return static_cast<wchar_t>(towlower(c)); });
  return full;
}

bool FileExists(const std::wstring& path) {
  const DWORD attrs = GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool DirExists(const std::wstring& path) {
  const DWORD attrs = GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0;
}

bool EnsureDirectoryRecursive(const std::wstring& raw_dir) {
  const std::wstring dir = TrimTrailingSeparators(raw_dir);
  if (dir.empty()) return false;
  if (DirExists(dir)) return true;

  const std::wstring parent = ParentDirOf(dir);
  if (!parent.empty() && parent != dir && !DirExists(parent)) {
    if (!EnsureDirectoryRecursive(parent)) {
      return false;
    }
  }
  if (CreateDirectoryW(dir.c_str(), nullptr) != 0) {
    return true;
  }
  return GetLastError() == ERROR_ALREADY_EXISTS || DirExists(dir);
}

bool GetFileSizeBytes(const std::wstring& path, uint64_t* out_size) {
  WIN32_FILE_ATTRIBUTE_DATA data{};
  if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &data)) {
    return false;
  }
  ULARGE_INTEGER sz{};
  sz.HighPart = data.nFileSizeHigh;
  sz.LowPart = data.nFileSizeLow;
  *out_size = sz.QuadPart;
  return true;
}

std::wstring QuoteWindowsArg(const std::wstring& arg) {
  if (!arg.empty() &&
      arg.find_first_of(L" \t\n\v\"") == std::wstring::npos) {
    return arg;
  }
  std::wstring out;
  out.push_back(L'"');
  for (size_t i = 0; i < arg.size(); ++i) {
    size_t backslashes = 0;
    while (i < arg.size() && arg[i] == L'\\') {
      ++backslashes;
      ++i;
    }
    if (i == arg.size()) {
      out.append(backslashes * 2, L'\\');
      break;
    }
    if (arg[i] == L'"') {
      out.append(backslashes * 2 + 1, L'\\');
      out.push_back(L'"');
    } else {
      out.append(backslashes, L'\\');
      out.push_back(arg[i]);
    }
  }
  out.push_back(L'"');
  return out;
}

std::wstring JoinQuotedArgs(const std::vector<std::wstring>& args) {
  std::wstring out;
  for (size_t i = 0; i < args.size(); ++i) {
    if (i > 0) out.push_back(L' ');
    out.append(QuoteWindowsArg(args[i]));
  }
  return out;
}

std::wstring FormatTimestamp() {
  SYSTEMTIME st{};
  GetLocalTime(&st);
  wchar_t buf[64]{};
  swprintf_s(buf, L"%04u-%02u-%02u %02u:%02u:%02u.%03u", st.wYear, st.wMonth,
             st.wDay, st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
  return buf;
}

std::wstring FormatWin32Error(DWORD code) {
  wchar_t* msg = nullptr;
  const DWORD flags = FORMAT_MESSAGE_ALLOCATE_BUFFER |
                      FORMAT_MESSAGE_FROM_SYSTEM |
                      FORMAT_MESSAGE_IGNORE_INSERTS;
  const DWORD len = FormatMessageW(
      flags, nullptr, code, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
      reinterpret_cast<LPWSTR>(&msg), 0, nullptr);
  std::wstring out;
  if (len > 0 && msg != nullptr) {
    out.assign(msg, len);
    while (!out.empty() && (out.back() == L'\r' || out.back() == L'\n' ||
                            out.back() == L' ')) {
      out.pop_back();
    }
    LocalFree(msg);
  }
  std::wstringstream ss;
  ss << L"Win32(" << code << L")";
  if (!out.empty()) {
    ss << L": " << out;
  }
  return ss.str();
}

std::wstring GetSelfExePath() {
  std::wstring buf(MAX_PATH, L'\0');
  for (;;) {
    const DWORD len = GetModuleFileNameW(nullptr, buf.data(),
                                         static_cast<DWORD>(buf.size()));
    if (len == 0) return {};
    if (len < buf.size() - 1) {
      buf.resize(len);
      return buf;
    }
    buf.resize(buf.size() * 2);
  }
}

std::wstring GetSystemTempDir() {
  wchar_t buf[MAX_PATH + 1]{};
  const DWORD len = GetTempPathW(MAX_PATH, buf);
  if (len == 0 || len > MAX_PATH) return L".";
  return TrimTrailingSeparators(std::wstring(buf, len));
}

class Logger {
 public:
  void Init(const std::wstring& path, bool append = false) {
    path_ = path;
    if (path_.empty()) return;
    const std::wstring parent = ParentDirOf(path_);
    if (!parent.empty()) {
      EnsureDirectoryRecursive(parent);
    }
    if (append && FileExists(path_)) {
      return;
    }
    std::ofstream ofs(path_, std::ios::binary | std::ios::trunc);
    if (ofs.is_open()) {
      const unsigned char bom[3] = {0xEF, 0xBB, 0xBF};
      ofs.write(reinterpret_cast<const char*>(bom), sizeof(bom));
    }
  }

  void Write(const std::wstring& tag, const std::wstring& message) {
    if (path_.empty()) return;
    std::ofstream ofs(path_, std::ios::binary | std::ios::app);
    if (!ofs.is_open()) return;
    const std::wstring line =
        L"[" + FormatTimestamp() + L"] [" + tag + L"] " + message + L"\r\n";
    const std::string utf8 = WideToUtf8(line);
    ofs.write(utf8.data(), static_cast<std::streamsize>(utf8.size()));
  }

  const std::wstring& path() const { return path_; }

 private:
  std::wstring path_;
};

bool ParseCommandLine(UpdaterOptions* opts) {
  int argc = 0;
  LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (argv == nullptr) return false;

  for (int i = 1; i < argc; ++i) {
    const std::wstring arg = argv[i];
    auto next_val = [&](std::wstring* out) -> bool {
      if (i + 1 >= argc) return false;
      *out = argv[++i];
      return true;
    };

    if (arg == L"--pid") {
      std::wstring val;
      if (next_val(&val)) {
        opts->old_pid = static_cast<DWORD>(wcstoul(val.c_str(), nullptr, 10));
      }
    } else if (arg == L"--source") {
      next_val(&opts->source_dir);
    } else if (arg == L"--target") {
      next_val(&opts->target_dir);
    } else if (arg == L"--exe") {
      next_val(&opts->target_exe);
    } else if (arg == L"--cleanup") {
      next_val(&opts->cleanup_dir);
    } else if (arg == L"--log") {
      next_val(&opts->log_path);
    } else if (arg == L"--elevated") {
      opts->elevated = true;
    } else if (arg == L"--no-relaunch") {
      opts->no_relaunch = true;
    } else if (arg == L"--silent-errors") {
      opts->silent_errors = true;
    } else if (arg == L"--relaunch-arg") {
      std::wstring val;
      if (next_val(&val)) {
        opts->relaunch_args.push_back(std::move(val));
      }
    }
  }

  LocalFree(argv);

  opts->source_dir = TrimTrailingSeparators(opts->source_dir);
  opts->target_dir = TrimTrailingSeparators(opts->target_dir);
  opts->cleanup_dir = TrimTrailingSeparators(opts->cleanup_dir);
  if (opts->log_path.empty()) {
    opts->log_path = JoinPath(JoinPath(GetSystemTempDir(), L"exmind_updates"),
                              L"last_update.log");
  }
  return !opts->source_dir.empty() && !opts->target_dir.empty() &&
         !opts->target_exe.empty();
}

bool QueryProcessImagePath(HANDLE proc, std::wstring* out_path) {
  std::wstring path_buf(1024, L'\0');
  for (;;) {
    DWORD size = static_cast<DWORD>(path_buf.size());
    if (QueryFullProcessImageNameW(proc, 0, path_buf.data(), &size)) {
      if (size == 0) return false;
      path_buf.resize(size);
      *out_path = std::move(path_buf);
      return true;
    }
    if (GetLastError() != ERROR_INSUFFICIENT_BUFFER ||
        path_buf.size() >= 32768) {
      return false;
    }
    path_buf.resize(path_buf.size() * 2);
  }
}

std::vector<DWORD> FindProcessesMatchingExe(const std::wstring& target_exe) {
  std::vector<DWORD> pids;
  const std::wstring target_norm = NormalizeForCompare(target_exe);
  if (target_norm.empty()) return pids;

  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return pids;

  const DWORD self_pid = GetCurrentProcessId();
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snap, &entry)) {
    do {
      if (entry.th32ProcessID == 0 || entry.th32ProcessID == self_pid) {
        continue;
      }
      HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE,
                                entry.th32ProcessID);
      if (proc != nullptr) {
        std::wstring proc_path;
        if (QueryProcessImagePath(proc, &proc_path) &&
            NormalizeForCompare(proc_path) == target_norm) {
          pids.push_back(entry.th32ProcessID);
        }
        CloseHandle(proc);
      }
    } while (Process32NextW(snap, &entry));
  }
  CloseHandle(snap);
  return pids;
}

bool WaitForTargetProcessesExit(const UpdaterOptions& opts,
                                Logger* log,
                                std::wstring* out_error) {
  const std::wstring target_norm = NormalizeForCompare(opts.target_exe);
  if (opts.old_pid != 0 && opts.old_pid != GetCurrentProcessId()) {
    HANDLE h_old = OpenProcess(
        SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, opts.old_pid);
    if (h_old != nullptr) {
      std::wstring old_path;
      const bool matches_target =
          QueryProcessImagePath(h_old, &old_path) &&
          NormalizeForCompare(old_path) == target_norm;
      if (matches_target) {
        log->Write(L"WAIT", L"Waiting for parent PID " +
                                std::to_wstring(opts.old_pid) + L" to exit...");
        const DWORD wait_res = WaitForSingleObject(h_old, 25000);
        if (wait_res == WAIT_OBJECT_0) {
          log->Write(L"WAIT", L"Parent process exited cleanly.");
        } else {
          log->Write(L"WAIT", L"WaitForSingleObject returned " +
                                  std::to_wstring(wait_res));
        }
      } else {
        log->Write(L"WAIT",
                   L"Parent PID " + std::to_wstring(opts.old_pid) +
                       L" does not match target exe (already exited or PID reused).");
      }
      CloseHandle(h_old);
    } else {
      log->Write(L"WAIT", L"Parent PID " + std::to_wstring(opts.old_pid) +
                              L" already exited.");
    }
  }

  // 等待同一安装目录下的其他主程序实例退出，避免 DLL 占用导致替换失败
  for (int attempt = 0; attempt < 25; ++attempt) {
    const auto running = FindProcessesMatchingExe(opts.target_exe);
    if (running.empty()) break;
    if (attempt == 0) {
      log->Write(L"WAIT", L"Detected " + std::to_wstring(running.size()) +
                              L" process(es) still locking target exe, waiting...");
    }
    Sleep(300);
  }

  const auto remaining = FindProcessesMatchingExe(opts.target_exe);
  if (!remaining.empty()) {
    if (out_error != nullptr) {
      std::wstringstream ss;
      ss << L"仍有 " << remaining.size() << L" 个 ExMind 进程正在运行（PID: ";
      for (size_t i = 0; i < remaining.size(); ++i) {
        if (i > 0) ss << L", ";
        ss << remaining[i];
      }
      ss << L"），请先完全退出 ExMind 后再试。";
      *out_error = ss.str();
    }
    return false;
  }

  // 给 Windows 内核短暂时间释放内存映射句柄（flutter_windows.dll / pdfium.dll 等）
  Sleep(300);
  return true;
}

DWORD ProbeDirectoryWritable(const std::wstring& dir) {
  if (!EnsureDirectoryRecursive(dir)) {
    return GetLastError();
  }
  const std::wstring probe =
      JoinPath(dir, L".exmind_update_probe_" +
                        std::to_wstring(GetCurrentProcessId()) + L".tmp");
  HANDLE h = CreateFileW(probe.c_str(), GENERIC_WRITE, 0, nullptr,
                         CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return GetLastError();
  }
  CloseHandle(h);
  DeleteFileW(probe.c_str());
  return ERROR_SUCCESS;
}

bool TrySelfElevate(const UpdaterOptions& opts, Logger* log,
                    DWORD* out_error) {
  const std::wstring self = GetSelfExePath();
  if (self.empty()) {
    *out_error = GetLastError();
    return false;
  }

  std::vector<std::wstring> args;
  if (opts.old_pid != 0) {
    args.push_back(L"--pid");
    args.push_back(std::to_wstring(opts.old_pid));
  }
  args.push_back(L"--source");
  args.push_back(opts.source_dir);
  args.push_back(L"--target");
  args.push_back(opts.target_dir);
  args.push_back(L"--exe");
  args.push_back(opts.target_exe);
  if (!opts.cleanup_dir.empty()) {
    args.push_back(L"--cleanup");
    args.push_back(opts.cleanup_dir);
  }
  if (!opts.log_path.empty()) {
    args.push_back(L"--log");
    args.push_back(opts.log_path);
  }
  if (opts.no_relaunch) {
    args.push_back(L"--no-relaunch");
  }
  if (opts.silent_errors) {
    args.push_back(L"--silent-errors");
  }
  for (const auto& extra : opts.relaunch_args) {
    args.push_back(L"--relaunch-arg");
    args.push_back(extra);
  }
  args.push_back(L"--elevated");

  const std::wstring param_str = JoinQuotedArgs(args);
  const std::wstring work_dir = GetSystemTempDir();

  SHELLEXECUTEINFOW sei{};
  sei.cbSize = sizeof(sei);
  sei.fMask = SEE_MASK_NOASYNC;
  sei.lpVerb = L"runas";
  sei.lpFile = self.c_str();
  sei.lpParameters = param_str.c_str();
  sei.lpDirectory = work_dir.c_str();
  sei.nShow = SW_HIDE;

  log->Write(L"ELEVATE", L"Requesting UAC elevation; handing off to elevated updater.");
  if (!ShellExecuteExW(&sei)) {
    *out_error = GetLastError();
    log->Write(L"ELEVATE", L"ShellExecuteExW failed: " + FormatWin32Error(*out_error));
    return false;
  }
  return true;
}

bool DeleteTreeRecursive(const std::wstring& path,
                         const std::wstring& preserve_file_norm,
                         bool* kept_any) {
  const DWORD attrs = GetFileAttributesW(path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) return true;

  if ((attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    if (!preserve_file_norm.empty() &&
        NormalizeForCompare(path) == preserve_file_norm) {
      if (kept_any != nullptr) *kept_any = true;
      return true;
    }
    if ((attrs & FILE_ATTRIBUTE_READONLY) != 0) {
      SetFileAttributesW(path.c_str(), attrs & ~FILE_ATTRIBUTE_READONLY);
    }
    return DeleteFileW(path.c_str()) != 0;
  }

  bool child_kept = false;
  const std::wstring pattern = JoinPath(path, L"*");
  WIN32_FIND_DATAW fd{};
  HANDLE h = FindFirstFileW(pattern.c_str(), &fd);
  if (h != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring name = fd.cFileName;
      if (name == L"." || name == L"..") continue;
      const std::wstring child = JoinPath(path, name);
      DeleteTreeRecursive(child, preserve_file_norm, &child_kept);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
  }

  if (child_kept) {
    if (kept_any != nullptr) *kept_any = true;
    return true;
  }
  if ((attrs & FILE_ATTRIBUTE_READONLY) != 0) {
    SetFileAttributesW(path.c_str(), attrs & ~FILE_ATTRIBUTE_READONLY);
  }
  return RemoveDirectoryW(path.c_str()) != 0;
}

void PerformRollback(RollbackJournal* journal, Logger* log) {
  size_t deleted_created = 0;
  for (auto it = journal->created_files.rbegin();
       it != journal->created_files.rend(); ++it) {
    const DWORD attrs = GetFileAttributesW(it->c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES) {
      if ((attrs & FILE_ATTRIBUTE_READONLY) != 0) {
        SetFileAttributesW(it->c_str(), attrs & ~FILE_ATTRIBUTE_READONLY);
      }
      if (DeleteFileW(it->c_str()) != 0) {
        ++deleted_created;
      }
    }
  }

  size_t restored_moved = 0;
  size_t failed_restores = 0;
  for (auto it = journal->moved_files.rbegin();
       it != journal->moved_files.rend(); ++it) {
    const std::wstring& backup_path = it->first;
    const std::wstring& original_path = it->second;
    if (!FileExists(backup_path)) continue;
    const std::wstring orig_parent = ParentDirOf(original_path);
    if (!orig_parent.empty()) {
      EnsureDirectoryRecursive(orig_parent);
    }
    const DWORD orig_attrs = GetFileAttributesW(original_path.c_str());
    if (orig_attrs != INVALID_FILE_ATTRIBUTES &&
        (orig_attrs & FILE_ATTRIBUTE_READONLY) != 0) {
      SetFileAttributesW(original_path.c_str(),
                         orig_attrs & ~FILE_ATTRIBUTE_READONLY);
    }
    if (MoveFileExW(backup_path.c_str(), original_path.c_str(),
                    MOVEFILE_REPLACE_EXISTING) != 0) {
      ++restored_moved;
    } else {
      ++failed_restores;
      log->Write(L"ROLLBACK", L"Failed to restore " + original_path +
                                  L" from " + backup_path + L" (" +
                                  FormatWin32Error(GetLastError()) + L")");
    }
  }

  if (journal->assets_backed_up && DirExists(journal->bak_assets)) {
    DeleteTreeRecursive(journal->dst_assets, L"", nullptr);
    if (MoveFileW(journal->bak_assets.c_str(),
                  journal->dst_assets.c_str()) != 0) {
      log->Write(L"ROLLBACK", L"Restored previous flutter_assets backup.");
    } else {
      ++failed_restores;
      log->Write(L"ROLLBACK", L"Failed to restore flutter_assets backup (" +
                                  FormatWin32Error(GetLastError()) + L")");
    }
  }

  if (failed_restores == 0 && !journal->backup_root.empty() &&
      DirExists(journal->backup_root)) {
    DeleteTreeRecursive(journal->backup_root, L"", nullptr);
  }

  log->Write(L"ROLLBACK",
             L"Rollback completed: deleted_created=" +
                 std::to_wstring(deleted_created) + L" restored_moved=" +
                 std::to_wstring(restored_moved) + L" failed_restores=" +
                 std::to_wstring(failed_restores));
}

bool CopySingleFileWithRetry(const std::wstring& src_file,
                             const std::wstring& dst_file,
                             const std::wstring& rel_file,
                             RollbackJournal* journal,
                             CopyStats* stats,
                             Logger* log,
                             std::wstring* out_error) {
  const std::wstring dst_parent = ParentDirOf(dst_file);
  if (!dst_parent.empty() && !EnsureDirectoryRecursive(dst_parent)) {
    const DWORD err = GetLastError();
    *out_error = L"无法创建目标目录 " + dst_parent + L"（" +
                 FormatWin32Error(err) + L"）";
    return false;
  }

  uint64_t expected_size = 0;
  const bool has_expected_size = GetFileSizeBytes(src_file, &expected_size);
  const bool existed_before = FileExists(dst_file);
  bool moved_to_backup = false;
  bool created_recorded = false;
  const std::wstring backup_path = JoinPath(journal->backup_root, rel_file);

  DWORD last_err = ERROR_SUCCESS;
  for (int attempt = 0; attempt < 15; ++attempt) {
    if (existed_before && !moved_to_backup) {
      const std::wstring bak_parent = ParentDirOf(backup_path);
      if (!bak_parent.empty() && !EnsureDirectoryRecursive(bak_parent)) {
        last_err = GetLastError();
        *out_error = L"无法创建回滚备份目录 " + bak_parent + L"（" +
                     FormatWin32Error(last_err) + L"）";
        return false;
      }
      const DWORD dst_attrs = GetFileAttributesW(dst_file.c_str());
      if (dst_attrs != INVALID_FILE_ATTRIBUTES &&
          (dst_attrs & FILE_ATTRIBUTE_READONLY) != 0) {
        SetFileAttributesW(dst_file.c_str(),
                           dst_attrs & ~FILE_ATTRIBUTE_READONLY);
      }
      if (MoveFileExW(dst_file.c_str(), backup_path.c_str(),
                      MOVEFILE_REPLACE_EXISTING) != 0) {
        moved_to_backup = true;
        journal->moved_files.emplace_back(backup_path, dst_file);
      } else {
        last_err = GetLastError();
        const bool lock_like = (last_err == ERROR_SHARING_VIOLATION ||
                                last_err == ERROR_LOCK_VIOLATION ||
                                last_err == ERROR_ACCESS_DENIED);
        // 若文件在多次重试后仍被占用（例如预览句柄锁住 DLL），尝试 PID 后缀原子改名让位再写入新文件
        if (lock_like && attempt >= 10 && FileExists(dst_file)) {
          const std::wstring aside = dst_file + L".old_pending." +
                                     std::to_wstring(GetCurrentProcessId());
          DeleteFileW(aside.c_str());
          if (MoveFileExW(dst_file.c_str(), aside.c_str(),
                          MOVEFILE_REPLACE_EXISTING) != 0) {
            if (CopyFileW(src_file.c_str(), dst_file.c_str(), FALSE) != 0) {
              uint64_t copied_size = 0;
              if (has_expected_size &&
                  GetFileSizeBytes(dst_file, &copied_size) &&
                  copied_size != expected_size) {
                DeleteFileW(dst_file.c_str());
                MoveFileExW(aside.c_str(), dst_file.c_str(),
                            MOVEFILE_REPLACE_EXISTING);
                last_err = ERROR_INVALID_DATA;
                Sleep(350);
                continue;
              }
              journal->moved_files.emplace_back(aside, dst_file);
              stats->files_copied++;
              stats->bytes_copied += expected_size;
              stats->files_renamed_aside++;
              log->Write(L"COPY",
                         L"Renamed locked file aside before replacing: " +
                             dst_file);
              return true;
            }
            last_err = GetLastError();
            // 写入新文件失败则恢复原文件
            MoveFileExW(aside.c_str(), dst_file.c_str(),
                        MOVEFILE_REPLACE_EXISTING);
          }
        }
        if (!lock_like && attempt >= 2) {
          break;
        }
        Sleep(350);
        continue;
      }
    } else if (!existed_before && !created_recorded) {
      journal->created_files.push_back(dst_file);
      created_recorded = true;
    }

    if (CopyFileW(src_file.c_str(), dst_file.c_str(), FALSE) != 0) {
      uint64_t copied_size = 0;
      if (has_expected_size && GetFileSizeBytes(dst_file, &copied_size) &&
          copied_size != expected_size) {
        last_err = ERROR_INVALID_DATA;
        DeleteFileW(dst_file.c_str());
        Sleep(350);
        continue;
      }
      stats->files_copied++;
      stats->bytes_copied += expected_size;
      return true;
    }

    last_err = GetLastError();
    const bool lock_like = (last_err == ERROR_SHARING_VIOLATION ||
                            last_err == ERROR_LOCK_VIOLATION ||
                            last_err == ERROR_ACCESS_DENIED);
    if (!lock_like && attempt >= 2) {
      break;
    }
    Sleep(350);
  }

  *out_error = L"复制文件失败：" + dst_file + L"（" +
               FormatWin32Error(last_err) + L"）";
  return false;
}

bool CopyTreeRecursive(const std::wstring& src_dir,
                       const std::wstring& dst_dir,
                       const std::wstring& rel_dir,
                       RollbackJournal* journal,
                       CopyStats* stats,
                       Logger* log,
                       std::wstring* out_error) {
  if (!EnsureDirectoryRecursive(dst_dir)) {
    const DWORD err = GetLastError();
    *out_error = L"无法创建目录 " + dst_dir + L"（" +
                 FormatWin32Error(err) + L"）";
    return false;
  }

  const std::wstring pattern = JoinPath(src_dir, L"*");
  WIN32_FIND_DATAW fd{};
  HANDLE h = FindFirstFileW(pattern.c_str(), &fd);
  if (h == INVALID_HANDLE_VALUE) {
    const DWORD err = GetLastError();
    if (err == ERROR_FILE_NOT_FOUND) return true;
    *out_error = L"无法遍历更新源目录 " + src_dir + L"（" +
                 FormatWin32Error(err) + L"）";
    return false;
  }

  bool ok = true;
  do {
    const std::wstring name = fd.cFileName;
    if (name == L"." || name == L"..") continue;
    const std::wstring src_child = JoinPath(src_dir, name);
    const std::wstring dst_child = JoinPath(dst_dir, name);
    const std::wstring rel_child =
        rel_dir.empty() ? name : JoinPath(rel_dir, name);
    if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      if (!CopyTreeRecursive(src_child, dst_child, rel_child, journal, stats,
                             log, out_error)) {
        ok = false;
        break;
      }
    } else {
      if (!CopySingleFileWithRetry(src_child, dst_child, rel_child, journal,
                                   stats, log, out_error)) {
        ok = false;
        break;
      }
    }
  } while (FindNextFileW(h, &fd));

  FindClose(h);
  return ok;
}

bool LaunchNonElevatedFromDesktopShell(const std::wstring& exe_path,
                                       const std::wstring& cmd_line,
                                       const std::wstring& work_dir,
                                       DWORD* out_pid,
                                       Logger* log) {
  HWND shell_hwnd = GetShellWindow();
  if (shell_hwnd == nullptr) return false;

  DWORD shell_pid = 0;
  GetWindowThreadProcessId(shell_hwnd, &shell_pid);
  if (shell_pid == 0) return false;

  HANDLE shell_proc =
      OpenProcess(PROCESS_QUERY_INFORMATION, FALSE, shell_pid);
  if (shell_proc == nullptr) return false;

  HANDLE shell_token = nullptr;
  BOOL opened = OpenProcessToken(shell_proc, TOKEN_DUPLICATE, &shell_token);
  CloseHandle(shell_proc);
  if (!opened || shell_token == nullptr) return false;

  HANDLE primary_token = nullptr;
  BOOL duped = DuplicateTokenEx(
      shell_token,
      TOKEN_QUERY | TOKEN_ASSIGN_PRIMARY | TOKEN_DUPLICATE |
          TOKEN_ADJUST_DEFAULT | TOKEN_ADJUST_SESSIONID,
      nullptr, SecurityImpersonation, TokenPrimary, &primary_token);
  CloseHandle(shell_token);
  if (!duped || primary_token == nullptr) return false;

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_SHOWNORMAL;

  PROCESS_INFORMATION pi{};
  std::wstring mutable_cmd = cmd_line;
  const BOOL created = CreateProcessWithTokenW(
      primary_token, LOGON_WITH_PROFILE, exe_path.c_str(),
      mutable_cmd.empty() ? nullptr : mutable_cmd.data(),
      CREATE_NEW_PROCESS_GROUP, nullptr, work_dir.c_str(), &si, &pi);
  CloseHandle(primary_token);

  if (!created) {
    log->Write(L"RELAUNCH",
               L"CreateProcessWithTokenW fallback triggered: " +
                   FormatWin32Error(GetLastError()));
    return false;
  }

  *out_pid = pi.dwProcessId;
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return true;
}

bool RelaunchTargetApp(const UpdaterOptions& opts, Logger* log,
                       std::wstring* out_error) {
  if (opts.no_relaunch) {
    log->Write(L"RELAUNCH", L"Skipped relaunch (--no-relaunch).");
    return true;
  }
  if (!FileExists(opts.target_exe)) {
    *out_error = L"重启失败：找不到目标程序 " + opts.target_exe;
    return false;
  }

  // 允许新拉起的 ExMind 窗口正常切到前台显示
  AllowSetForegroundWindow(ASFW_ANY);

  std::vector<std::wstring> full_argv;
  full_argv.push_back(opts.target_exe);
  for (const auto& extra : opts.relaunch_args) {
    full_argv.push_back(extra);
  }
  const std::wstring cmd_line = JoinQuotedArgs(full_argv);

  // 若当前处于 UAC 提权态，优先借桌面 Shell 令牌以普通用户权限拉起 ExMind
  if (opts.elevated) {
    DWORD new_pid = 0;
    if (LaunchNonElevatedFromDesktopShell(opts.target_exe, cmd_line,
                                          opts.target_dir, &new_pid, log)) {
      log->Write(L"RELAUNCH",
                 L"Launched non-elevated ExMind via desktop shell token. PID=" +
                     std::to_wstring(new_pid));
      return true;
    }
  }

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_SHOWNORMAL;

  PROCESS_INFORMATION pi{};
  std::wstring mutable_cmd = cmd_line;
  if (CreateProcessW(opts.target_exe.c_str(), mutable_cmd.data(), nullptr,
                     nullptr, FALSE, CREATE_NEW_PROCESS_GROUP, nullptr,
                     opts.target_dir.c_str(), &si, &pi)) {
    const DWORD new_pid = pi.dwProcessId;
    // 短暂确认进程没有瞬间崩溃退出
    const DWORD wait_rc = WaitForSingleObject(pi.hProcess, 350);
    DWORD exit_code = STILL_ACTIVE;
    if (wait_rc == WAIT_OBJECT_0) {
      GetExitCodeProcess(pi.hProcess, &exit_code);
    }
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);

    if (wait_rc == WAIT_OBJECT_0 && exit_code != 0) {
      *out_error = L"新版本已启动但立即异常退出（退出码 " +
                   std::to_wstring(exit_code) + L"）";
      log->Write(L"RELAUNCH", *out_error);
      return false;
    }
    log->Write(L"RELAUNCH", L"Launched ExMind cleanly via CreateProcessW. PID=" +
                                std::to_wstring(new_pid));
    return true;
  }

  const DWORD cp_err = GetLastError();
  log->Write(L"RELAUNCH",
             L"CreateProcessW failed (" + FormatWin32Error(cp_err) +
                 L"), trying ShellExecuteExW...");

  const std::wstring extra_params = JoinQuotedArgs(opts.relaunch_args);
  SHELLEXECUTEINFOW sei{};
  sei.cbSize = sizeof(sei);
  sei.fMask = SEE_MASK_NOCLOSEPROCESS;
  sei.lpVerb = L"open";
  sei.lpFile = opts.target_exe.c_str();
  sei.lpParameters = extra_params.empty() ? nullptr : extra_params.c_str();
  sei.lpDirectory = opts.target_dir.c_str();
  sei.nShow = SW_SHOWNORMAL;
  if (ShellExecuteExW(&sei)) {
    if (sei.hProcess != nullptr) {
      CloseHandle(sei.hProcess);
    }
    log->Write(L"RELAUNCH", L"Launched ExMind via ShellExecuteExW.");
    return true;
  }

  const DWORD se_err = GetLastError();
  *out_error = L"无法自动重启 ExMind（CreateProcessW: " +
               FormatWin32Error(cp_err) + L"；ShellExecuteExW: " +
               FormatWin32Error(se_err) + L"）";
  return false;
}

void ShowUserError(const UpdaterOptions& opts, const std::wstring& body,
                   const Logger& log) {
  if (opts.silent_errors) return;
  std::wstring full = body;
  if (!log.path().empty()) {
    full += L"\r\n\r\n诊断日志：" + log.path();
  }
  MessageBoxW(nullptr, full.c_str(), L"ExMind 自动更新",
              MB_OK | MB_ICONERROR | MB_TOPMOST);
}

void CleanupTempPayload(const UpdaterOptions& opts, Logger* log) {
  if (opts.cleanup_dir.empty() || !DirExists(opts.cleanup_dir)) return;

  // 先切出清理目录，避免当前工作目录句柄阻止删除子目录
  SetCurrentDirectoryW(GetSystemTempDir().c_str());

  const std::wstring self_norm = NormalizeForCompare(GetSelfExePath());
  bool kept_self = false;
  DeleteTreeRecursive(opts.cleanup_dir, self_norm, &kept_self);
  log->Write(L"CLEANUP",
             kept_self
                 ? L"Cleaned staged payload & zip (updater exe will be purged on next ExMind launch)."
                 : L"Removed entire temporary update directory.");
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance,
                      _In_opt_ HINSTANCE prev_instance,
                      _In_ LPWSTR command_line,
                      _In_ int show_command) {
  UpdaterOptions opts;
  if (!ParseCommandLine(&opts)) {
    MessageBoxW(nullptr,
                L"ExMind 自动更新程序缺少必要启动参数（--source / --target / --exe），请通过 ExMind 应用内更新触发。",
                L"ExMind 自动更新", MB_OK | MB_ICONINFORMATION);
    return 2;
  }

  Logger log;
  log.Init(opts.log_path, opts.elevated);
  log.Write(L"START", L"Updater PID=" + std::to_wstring(GetCurrentProcessId()) +
                          L" elevated=" + (opts.elevated ? L"true" : L"false"));
  log.Write(L"ARGS", L"old_pid=" + std::to_wstring(opts.old_pid) +
                         L" source=" + opts.source_dir + L" target=" +
                         opts.target_dir + L" exe=" + opts.target_exe);

  const std::wstring exe_name = BaseNameOf(opts.target_exe);
  const std::wstring staged_exe = JoinPath(opts.source_dir, exe_name);
  if (!DirExists(opts.source_dir) || !FileExists(staged_exe)) {
    const std::wstring err =
        L"更新暂存目录无效或缺少核心可执行文件：" + staged_exe;
    log.Write(L"ERROR", err);
    ShowUserError(opts, err, log);
    std::wstring dummy_err;
    RelaunchTargetApp(opts, &log, &dummy_err);
    return 3;
  }

  std::wstring wait_err;
  if (!WaitForTargetProcessesExit(opts, &log, &wait_err)) {
    log.Write(L"ERROR", wait_err);
    ShowUserError(opts, wait_err, log);
    return 8;
  }

  // 检查目标目录写权限；如安装在 Program Files 等受保护路径则自动申请一次 UAC 提权
  const DWORD write_err = ProbeDirectoryWritable(opts.target_dir);
  if (write_err != ERROR_SUCCESS) {
    log.Write(L"PRIVILEGE", L"Target directory not writable (" +
                                FormatWin32Error(write_err) + L")");
    if (!opts.elevated &&
        (write_err == ERROR_ACCESS_DENIED ||
         write_err == ERROR_PRIVILEGE_NOT_HELD)) {
      DWORD elev_err = ERROR_SUCCESS;
      if (TrySelfElevate(opts, &log, &elev_err)) {
        return 0;
      }
      const std::wstring msg =
          elev_err == ERROR_CANCELLED
              ? L"更新需要管理员权限才能写入安装目录，您已取消授权，将重新打开当前版本。"
              : L"请求管理员权限失败（" + FormatWin32Error(elev_err) +
                    L"），已中止更新。";
      log.Write(L"ERROR", msg);
      ShowUserError(opts, msg, log);
      std::wstring dummy_err;
      RelaunchTargetApp(opts, &log, &dummy_err);
      return 4;
    }

    const std::wstring msg = L"安装目录不可写入：" + opts.target_dir + L"（" +
                             FormatWin32Error(write_err) + L"）";
    log.Write(L"ERROR", msg);
    ShowUserError(opts, msg, log);
    std::wstring dummy_err;
    RelaunchTargetApp(opts, &log, &dummy_err);
    return 5;
  }

  // 创建本次更新专属同卷回滚备份目录（支持原子改名备份与失败完整回滚）
  const std::wstring rollback_dir = JoinPath(
      opts.target_dir,
      L".__exmind_rollback_" + std::to_wstring(GetCurrentProcessId()));
  if (DirExists(rollback_dir)) {
    DeleteTreeRecursive(rollback_dir, L"", nullptr);
  }
  if (!EnsureDirectoryRecursive(rollback_dir)) {
    const DWORD err = GetLastError();
    const std::wstring msg = L"无法创建更新回滚备份目录：" + rollback_dir +
                             L"（" + FormatWin32Error(err) + L"）";
    log.Write(L"ERROR", msg);
    ShowUserError(opts, msg, log);
    std::wstring dummy_err;
    RelaunchTargetApp(opts, &log, &dummy_err);
    return 6;
  }

  RollbackJournal journal;
  journal.backup_root = rollback_dir;
  journal.dst_assets =
      JoinPath(JoinPath(opts.target_dir, L"data"), L"flutter_assets");
  journal.bak_assets = JoinPath(rollback_dir, L"__flutter_assets_backup");

  // 安全备份旧版 flutter_assets，避免版本切换残留旧资源并在失败时支持完整回滚
  const std::wstring src_assets =
      JoinPath(JoinPath(opts.source_dir, L"data"), L"flutter_assets");
  if (DirExists(src_assets) && DirExists(journal.dst_assets)) {
    DWORD assets_err = ERROR_SUCCESS;
    for (int i = 0; i < 6; ++i) {
      if (MoveFileW(journal.dst_assets.c_str(),
                    journal.bak_assets.c_str()) != 0) {
        journal.assets_backed_up = true;
        log.Write(L"ASSETS",
                   L"Moved old flutter_assets into rollback backup for clean replacement.");
        break;
      }
      assets_err = GetLastError();
      Sleep(250);
    }
    if (!journal.assets_backed_up) {
      const std::wstring msg = L"无法备份旧版 flutter_assets 资源目录（" +
                               FormatWin32Error(assets_err) +
                               L"），已中止更新以避免资源混杂。";
      log.Write(L"ERROR", msg);
      DeleteTreeRecursive(rollback_dir, L"", nullptr);
      ShowUserError(opts, msg, log);
      std::wstring dummy_err;
      RelaunchTargetApp(opts, &log, &dummy_err);
      return 6;
    }
  }

  CopyStats stats{};
  std::wstring copy_err;
  if (!CopyTreeRecursive(opts.source_dir, opts.target_dir, L"", &journal,
                         &stats, &log, &copy_err)) {
    log.Write(L"ERROR", copy_err);
    PerformRollback(&journal, &log);
    ShowUserError(opts, L"自动替换更新文件失败：\r\n" + copy_err, log);
    std::wstring dummy_err;
    RelaunchTargetApp(opts, &log, &dummy_err);
    return 6;
  }

  if (DirExists(rollback_dir)) {
    DeleteTreeRecursive(rollback_dir, L"", nullptr);
  }

  log.Write(L"COPY", L"Replaced " + std::to_wstring(stats.files_copied) +
                         L" files (" + std::to_wstring(stats.bytes_copied) +
                         L" bytes, renamed_aside=" +
                         std::to_wstring(stats.files_renamed_aside) + L").");

  std::wstring launch_err;
  if (!RelaunchTargetApp(opts, &log, &launch_err)) {
    log.Write(L"ERROR", launch_err);
    ShowUserError(opts,
                  L"更新文件已替换完成，但未能自动拉起新版本 ExMind：\r\n" +
                      launch_err + L"\r\n请手动重新打开 ExMind。",
                  log);
    CleanupTempPayload(opts, &log);
    return 7;
  }

  CleanupTempPayload(opts, &log);
  log.Write(L"DONE", L"Update applied and ExMind relaunched successfully.");
  return 0;
}
