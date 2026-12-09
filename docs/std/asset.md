# std.asset: files, paths, asset loading, config and JSON

`use std.asset`. Source: `std/asset.marv`. Everything goes through raw Linux system calls: a
program using this module stays a static, libc-free executable. Built with `--target windows`
it calls kernel32.dll and also accepts Windows paths: see [Windows](#windows).

- file and directory operations, the per-user data and config directories, path helpers
- `Assets`: loads files relative to a root directory, caches them, and tells when a file
  changed on disk (hot reload)
- `Config`: a reader for `key = value` / INI-style settings files
- `Json`: a small JSON reader that yields a navigable tree

Failures are ordinary results (`false`, `-1`, an empty list, `nil`), never a panic: a missing
file is a situation, not a bug. Paths are relative to the working directory of the process
unless they start with `/`, and are limited to 4095 bytes (longer paths fail with error 36).

**Why it failed.** The functions that open, read, write, create or delete (`read_bytes`,
`write_bytes`, `remove_file`, `rename`, `remove_dir`, `make_dir`, `list_dir`, and the loader built on
them) record their outcome: right after a failure `io_error()` is the OS error number and
`error_text(io_error())` its text (`no such file or directory`, ...); after a success
`io_error()` is 0. Both are core functions (language reference, "Standard library").

**Allocation.** Functions that return file contents, lists, joined paths or parsed data
allocate from the arena in use (see [mem](mem.md)); wrap temporary work in
`mark()`/`release()`, `frame_begin()`/`frame_end()` or a `Region`. The queries `file_exists`, `is_dir`,
`file_size`, `modified_time` and `changed` do not allocate and are fine to call every frame.

## Files and directories

| Declaration | Description |
|-------------|-------------|
| `file_exists(path: str) -> bool` | True if `path` names an existing file or directory. |
| `is_dir(path: str) -> bool` | True if `path` names a directory. |
| `file_size(path: str) -> i64` | Size in bytes, or -1 if the file does not exist. |
| `modified_time(path: str) -> i64` | Time of the last modification in nanoseconds since 1970, or 0 if the file does not exist. Compare two readings to detect a change. |
| `read_bytes(path: str) -> ([]u8, bool)` | The whole file; `(empty, false)` if it cannot be opened or cannot be read (a directory, for example). One allocation of exactly the file size. Since `str` is `[]u8`, this also reads text. |
| `write_bytes(path: str, data: []u8) -> bool` | Creates or replaces the file; `false` on failure. Does not create directories. |
| `remove_file(path: str) -> bool` | Deletes a file. |
| `rename(from: str, to: str) -> bool` | Gives a file or directory another name or place on the same file system; an existing file `to` is replaced. |
| `make_dir(path: str) -> bool` | Creates a directory and any missing parents; true if the directory exists afterwards (also when it existed before). |
| `make_dir(path: str, perm: i64) -> bool` | The same; the directory itself gets the permission bits `perm` from its creation (less the umask: `0o700` only its owner enters), the parents the usual `0o755`. One that existed keeps its bits. Windows: no bits. |
| `remove_dir(path: str) -> bool` | Deletes an empty directory. |
| `list_dir(path: str) -> []str` | Names of the entries of a directory, without `.` and `..`, sorted by byte value (so the order is the same on every machine); empty if the directory cannot be read. Names only: join them with the directory to open them. |

Typed data round-trips through the byte views of [mem](mem.md):
`write_bytes(path, as_bytes(vertices))` and `from_bytes[Vertex](data)`.

`file_exists`, `is_dir`, `file_size` and `modified_time` follow symbolic links: they tell
about what a link points to (a link to nothing does not exist). `list_dir` gives the names in
the directory, links among them, as they are. `write_bytes` and `write_file` write the whole
file in one go, do not wait for the disk (no sync) and create the file readable by everybody
(0o644 less the umask); for anything else see the next section.

## Open files

For files too large to hold in memory, files written as the data arrives, files that must not
be readable by others, and files that have to survive a crash.

| Declaration | Description |
|-------------|-------------|
| `struct File { fd: i64, open: bool }` | An open file. The zero value is no file: every function then fails with `io_error()` 9. Copies are the same open file. `File{fd: d, open: true}` makes one of a descriptor (Windows: a handle) the program opened itself, a supported use: every function here then works on it, `file_close` closes it. |
| `file_open(path: str) -> (File, bool)` | Opens a file for reading from its start. |
| `file_create(path: str, perm: i64) -> (File, bool)` | Creates the file, or empties the one that is there, for writing. `perm` are its permission bits, in effect before the first byte is written: `0o600` only the owner reads and writes, `0o644` everybody reads. A new file gets them less the umask; a file that existed loses the bits that are not in `perm`. |
| `file_create_new(path: str, perm: i64) -> (File, bool)` | Creates a new file for writing, with `perm` from the start, and fails (`io_error()` 17, "file exists") if anything has that name: a file, a directory or a symbolic link, which is never followed (also one that points nowhere). The file is then surely new and the program's own: for secrets, lock files and partial files, and in directories others can write to (Linux, macOS: `O_EXCL \| O_NOFOLLOW`; Windows: `CREATE_NEW`). |
| `file_append(path: str, perm: i64) -> (File, bool)` | Opens for writing at the end, creating the file if it is missing. Every write goes to the end, also when other processes write to the file (a log). |
| `file_read(f: *File, buf: []u8) -> i64` | Reads up to `len(buf)` bytes after what was read before: the number read (less than `len(buf)` only at the end of a file on disk), 0 at the end, -1 on failure. |
| `file_write(f: *File, data: []u8) -> bool` | Writes all of `data` after what was written before. |
| `file_write_at(f: *File, data: []u8, offset: i64) -> bool` | Writes all of `data` at byte `offset`, leaving the place of `file_write` alone: for parts filled in later, like the sizes in a header. Not for a file of `file_append`. |
| `file_sync(f: *File) -> bool` | Waits until what was written is on the disk (Linux `fsync`, macOS `F_FULLFSYNC`, Windows `FlushFileBuffers`). Takes milliseconds. |
| `file_close(f: *File) -> bool` | Closes the file; `f` is no file afterwards. Does not sync. |
| `dir_sync(path: str) -> bool` | Waits until the entries of a directory are on the disk: what was created, removed or renamed in it. Windows: only checks that the directory is there (NTFS journals directory changes itself). |
| `file_lock(f: *File, exclusive: bool, wait: bool) -> bool` | Locks the open file: `exclusive` (one holder) or shared (many, no exclusive one). With `wait` it waits for the lock; without, `false` at once (`io_error()` 11) when another holds a conflicting one. A second lock call on the same `File` changes its kind. |
| `file_unlock(f: *File) -> bool` | Gives the lock up (`true` also if there was none). |

All return `false` / -1 with `io_error()` on failure; none panics. A file that is not closed
stays open until the program ends.

**Locks** are advisory: they keep out only those who lock the same file too (another process,
or another `File` of this program: two opens of one file conflict), never a plain read, write
or delete. A lock lasts until `file_unlock`, `file_close` or the end of the process, also a
crash, so a stale lock never stays behind. One server per data directory: `file_create_new`
or `file_open` a lock file in it, `file_lock(&f, true, false)`, and refuse to start when that
fails. Linux and macOS: `flock`; Windows: `LockFileEx` on one byte far beyond any data, so that
reads and writes of the file are not blocked (a Windows lock on the data itself would be
mandatory); there a shared lock needs a file that can be read (`file_open`,
`file_create_new`), not one of `file_create` or `file_append` (`io_error()` 13). Not for files on network file systems, where locks may be emulated or ignored.

To replace a file so that after a crash either the old or the new content is there, never a
part: write the new content to a temporary file in the same directory, `file_sync` and
`file_close` it, `rename` it over the old file, then `dir_sync` the directory.

```
fn save(path: str, data: []u8) -> bool {
    tmp := concat(path, ".tmp")
    f, ok := file_create(tmp, 0o600)
    if !ok { return false }
    ok = file_write(&f, data) && file_sync(&f)
    ok = file_close(&f) && ok
    return ok && rename(tmp, path) && dir_sync(path_dir(path))
}
```

## File information and permissions

| Declaration | Description |
|-------------|-------------|
| `enum FileKind { Missing, Regular, Directory, Symlink, Other }` | What a path names. `Other`: a pipe (FIFO), socket or device; reading one as a file may wait forever. `Missing` is the zero value. |
| `struct FileInfo { kind: FileKind, size: i64, mtime: i64, mode: i64, device: i64 }` | `mtime`: nanoseconds since 1970. `mode`: the permission bits (`0o644`). `device`: the file system; two paths with the same `device` are on the same one (a `rename` between them works). |
| `file_info(path: str, follow: bool) -> (FileInfo, bool)` | `(FileInfo{}, false)` if there is nothing or it cannot be looked at. `follow`: for a symbolic link tell about what it points to; without it about the link itself (`Symlink`). |
| `set_permissions(path: str, mode: i64) -> bool` | Sets the permission bits (following links). |
| `set_modified_time(path: str, ns: i64) -> bool` | Sets the time of the last modification: for tests of code that looks at the age of files. |
| `walk_dir(path: str) -> []str` | The regular files in a directory and all directories below it, as paths relative to `path` with `/` between the parts, each directory in the order of `list_dir`. Symbolic links, pipes, sockets and devices are left out, links to directories are not entered, what cannot be read is skipped. |
| `walk_dir_checked(path: str) -> ([]str, []str)` | The same, and the paths (relative to `path`, `"."` for `path` itself) of what could not be read: directories that could not be listed (or lie more than 64 deep) and entries whose information could not be read. An empty second list: nothing was missed (for a backup that must be complete). |

**Windows** has no permission bits. `perm` / `mode` without `0o200` (the owner may write) makes
the file read-only (the attribute), with it writable; `FileInfo.mode` is `0o666` or `0o444`
(a directory `0o777` or `0o555`). Who may open a file is decided by its access control list,
inherited from the directory: in a user's own directories (see
[Per-user directories](#per-user-directories)) that is the user, administrators and the
system. `device` is the volume's serial number.

## Per-user directories

| Declaration | Description |
|-------------|-------------|
| `data_dir(app: str) -> (str, bool)` | The directory for the data of application `app` (save games, high scores) of the user running the program, **created** with its missing parents. |
| `config_dir(app: str) -> (str, bool)` | The same for its settings. |

| | `data_dir` | `config_dir` |
|---|---|---|
| Linux | `$XDG_DATA_HOME/app`, else `$HOME/.local/share/app` | `$XDG_CONFIG_HOME/app`, else `$HOME/.config/app` |
| Windows | `%APPDATA%/app`, else `%USERPROFILE%/AppData/Roaming/app` | the same as `data_dir` |
| macOS | `$HOME/Library/Application Support/app` | the same as `data_dir` |

- **Result.** `(path, true)` when the directory exists afterwards (also when it existed before);
  `(path, false)` when it could not be created (`io_error()` says why: a file in the way,
  no permission); `("", false)` when the environment names no base directory (on Linux
  `HOME` unset or empty, on Windows neither `APPDATA` nor `USERPROFILE`): nothing is created
  and `io_error()` is 2 (`no such file or directory`). A game can then keep its settings in
  memory or fall back to a directory of its own choice.
- An XDG variable that is empty or not an absolute path is ignored, as the XDG base directory
  specification asks. The path is built with `path_join` (`/` between the parts, also after
  the `C:\Users\...` of Windows). `app` is a relative name and may have several components
  (`"studio/game"`); `""` gives the base directory itself.
- They read the environment each time and allocate the path: call them once at start-up.

```
dir, ok := data_dir("star_miner")
if ok { write_bytes(path_join(dir, "save.json"), save_text) }
```

## Paths

All of these work on text only (no file system access). Except for `path_join` they return
views of their argument and do not allocate.

| Declaration | Description | Examples |
|-------------|-------------|----------|
| `path_join(a: str, b: str) -> str` | `a` and `b` with exactly one `/` between them (trailing slashes of `a` are dropped); `b` alone if `a` is empty or `b` is absolute, `a` alone if `b` is empty. | `("a", "b")` → `a/b`, `("a//", "b")` → `a/b`, `("/", "b")` → `/b`, `("", "b")` → `b`, `("a", "/b")` → `/b` |
| `path_dir(p: str) -> str` | Everything before the last `/`. | `a/b/c.png` → `a/b`, `c.png` → empty, `/c` → `/` |
| `path_base(p: str) -> str` | The last component: the text after the last `/` (empty if `p` ends in `/`, like Python's `os.path.basename`). | `a/b/c.png` → `c.png`, `a/b/` → empty |
| `path_ext(p: str) -> str` | Extension of the last component, without the dot: the text after its last dot, unless only dots come before that dot. | `a/b/c.png` → `png`, `x.tar.gz` → `gz`, `Makefile`, `.hidden`, `..` → empty, `a.` → empty |
| `path_stem(p: str) -> str` | The last component without its extension (and its dot). | `a/b/c.png` → `c`, `x.tar.gz` → `x.tar`, `a.` → `a`, `.hidden` → `.hidden`, `..` → `..` |

`path_stem` and `path_ext` follow Python's `pathlib.PurePath(p).stem` / `.suffix` (without its
dot) for every path whose last component is not empty or `.`. Unlike `pathlib`, the last
component is taken from the text as it is: `a/b/` has an empty one, `a/.` has `.`.

### Windows

With `--target windows`, `\` separates components as well as `/`, and a path may start with a
root: a drive with a separator (`C:/x`, `C:\x`: absolute), a drive alone (`C:x`: relative to
the working directory of drive C), `\\server\share\`, or a separator (the current drive).
`path_join` treats any root in `b` as absolute and joins a bare drive without a separator;
`path_dir` and `path_base` never split a root; everything they build uses `/`, which Windows
accepts everywhere. Names compare without regard to case in Windows itself, but
`list_dir` returns them as stored and sorts them by byte value.

| Call | Linux | Windows |
|------|-------|---------|
| `path_join("C:", "x")` | `C:/x` | `C:x` |
| `path_join("a", "C:\x")` | `a/C:\x` | `C:\x` |
| `path_join("a\", "b")` | `a\/b` | `a/b` |
| `path_dir("C:\x")` | empty | `C:\` |
| `path_dir("a\b/c")` | `a\b` | `a\b` |
| `path_base("C:x")` | `C:x` | `x` |

The file functions convert paths to UTF-16 (`CreateFileW`, `FindFirstFileW`, ...): names may
hold any text; invalid UTF-8 becomes U+FFFD. `io_error()` is the Linux error number of the
same situation (`not a directory` for a path that goes through a file, `is a directory`,
`file name too long` for a name of more than 255 units, ...). What differs from Linux:

- **Long paths.** A path of more than 260 UTF-16 units works on every Windows, also without
  the registry setting `LongPathsEnabled`: the library turns a path of 248 units or more once
  made absolute (absolute or relative, with `/` or `\`, `.` and `..`; a short relative path in
  a deep working directory as well) into the extended-length form, the
  full path after `\\?\` (`\\?\C:\saves\...`, `\\?\UNC\server\share\...`), before Windows
  sees it. A path written in that form is taken as it is: from the drive, without `.` or
  `..`; `/` may separate components there too, so `path_join` works on it. A single name is
  still at most 255 units (`file name too long`).
- **Names.** Upper and lower case name the same file (`Save.dat`, `save.dat`); the name keeps
  the case it was created with. No name has one of `< > : " | ? *` or a control character
  (`invalid argument`), or ends in a dot or a space (Windows drops them: `"a."` is `"a"`).
  `NUL`, `CON`, `AUX`, `PRN`, `COM1`..., `LPT1`... in any directory are devices, on older
  Windows versions also with an extension (`nul.txt`): writing to `NUL` succeeds and stores
  nothing.
- **Files in use.** A file that another program has open without sharing it cannot be read,
  written, deleted or renamed meanwhile: `device or resource busy` (16). The file functions
  themselves share everything while they have a file open. The file of a running program
  cannot be deleted or written, but renamed.
- **`rename`** replaces an existing file `to`, but not one that is read-only (`permission
  denied`) or that some program has open. A directory replaces no existing directory
  (`permission denied`; Linux: an empty one); a file and a directory never replace each other
  (`not a directory` / `is a directory`, as on Linux).
- **Read-only files.** `write_bytes` and `remove_file` fail with `permission denied` (Linux
  removes the file if the directory is writable); `rename` of the file itself works. Hidden
  and system files are replaced by `write_bytes` and stay hidden.
- A directory has size 0 (Linux: the size of its entry table). `modified_time` has a
  resolution of 100 ns.

## Asset loader

| Declaration | Description |
|-------------|-------------|
| `struct Assets { root: str, cache: Map[str, Asset] }` | A root directory and the files loaded from it so far. |
| `struct Asset { data: []u8, mtime: i64 }` | A cache entry: the bytes and the file's modification time when it was read. |
| `assets_new(root: str) -> Assets` | A loader for the files under `root` (`""` = the working directory). |
| `load(a: *Assets, name: str) -> ([]u8, bool)` | The content of `root/name`. The first call reads the file; later calls return the same cached slice without touching the disk. `(empty, false)` if the file cannot be read. |
| `reload(a: *Assets, name: str) -> ([]u8, bool)` | Reads the file again and replaces the cache entry. If reading fails, returns `(empty, false)` and keeps the old entry. |
| `changed(a: *Assets, name: str) -> bool` | True if `name` was loaded and its file has a different modification time now. One `stat` call, no allocation. |

Names are paths relative to the root (`"levels/one.json"`). Loaded data is shared by everyone
who asks for the same name: treat it as read-only. The cache only grows; data replaced by
`reload` stays in the arena until a release reaches it, so reload during development, not as a
per-frame mechanism.

Hot reload is polling: every so often ask `changed` for the assets you care about, `reload`
those that did and rebuild what was derived from them (textures, parsed configs):

```
if assets.changed("tuning.ini") {
    text, ok := assets.reload("tuning.ini")
    if ok { game.tuning = config_parse(text) }
}
```

## Config files

```
# a comment
title = Star Miner
[video]
width = 1920          ; comments may follow a value after white space
tint = #ff8800        # a '#' directly after other text belongs to the value
label = "  quoted: spaces, # and ; are kept  "
```

A line `[section]` prefixes the keys that follow with `section.` (`video.width`). White space
around keys and values is trimmed. `#` or `;` starts a comment at the beginning of a line or
after white space. A value in double quotes is taken literally. Lines without `=` are ignored.
A key that occurs twice keeps its last value.

| Declaration | Description |
|-------------|-------------|
| `struct Config { values: Map[str, str], keys: Vec[str] }` | `keys`: every key once, in file order (`c.keys.items()`). `values`: key → text. |
| `config_parse(text: str) -> Config` | Parses config text. Values are views into `text`, which must stay alive as long as the `Config`. |
| `config_load(path: str) -> (Config, bool)` | Reads and parses a file; an empty config and `false` if it cannot be read. |
| `has(c: *Config, key: str) -> bool` | True if the key is present. |
| `get_str(c: *Config, key: str, default: str) -> str` | The value as text. |
| `get_i64(c: *Config, key: str, default: i64) -> i64` | The value as a decimal integer. |
| `get_f64(c: *Config, key: str, default: f64) -> f64` | The value as a number. |
| `get_f32(c: *Config, key: str, default: f32) -> f32` | The value as an `f32`, rounded once from the text. |
| `get_bool(c: *Config, key: str, default: bool) -> bool` | `true`/`yes`/`on`/`1` or `false`/`no`/`off`/`0` (lower case). |

Every getter returns `default` when the key is missing or its text does not parse as the
requested type, so a settings file only needs to list what differs from the defaults.

## JSON

| Declaration | Description |
|-------------|-------------|
| `enum JsonKind { JsonNull, JsonBool, JsonNumber, JsonString, JsonArray, JsonObject }` | The kind of a value. |
| `struct Json { kind: JsonKind, num: f64, text: str, key: str, items: []Json }` | One value. `num`: the number, or 1.0/0.0 for true/false. `text`: the string, or the number as written. `key`: the member name when the value is a member of an object. `items`: the elements of an array or the members of an object, in document order, stored contiguously. |
| `json_parse(text: str) -> (*Json, bool)` | Parses a complete document; `(nil, false)` if it is not valid JSON. |
| `json_error_line(text: str) -> i64` | The 1-based line of the first syntax error, or 0 if the text is valid. For error messages after `json_parse` failed. |
| `get(v: *Json, key: str) -> *Json` | The member `key` of an object; `nil` if `v` is not an object or has no such member. |
| `at(v: *Json, i: i64) -> *Json` | Element `i` of an array (or member `i` of an object); `nil` if out of range. |
| `count(v: *Json) -> i64` | Number of elements or members; 0 for anything else. |
| `as_str(v: *Json, default: str) -> str` | The string, or `default` if `v` is not a string. |
| `as_f64(v: *Json, default: f64) -> f64` | The number, or `default` if `v` is not a number. |
| `as_f32(v: *Json, default: f32) -> f32` | The number as an `f32`, rounded once from the text as written. |
| `as_i64(v: *Json, default: i64) -> i64` | The number as an integer: exact for integer literals (all 64 bits), truncated toward zero otherwise; `default` if `v` is not a number or the number lies outside the range of `i64` (`1e19`, `-1e400`), like the other accessors for a value they cannot represent. |
| `as_bool(v: *Json, default: bool) -> bool` | The boolean, or `default` if `v` is not a boolean. |
| `is_null(v: *Json) -> bool` | True if `v` is a JSON `null` (false for `nil`, i.e. for a missing value). |

Every accessor accepts `nil` and values of the wrong kind, so a lookup can be written as one
chain and checked once, at the end, through the default:

```
width := root.get("window").get("size").at(0).as_i64(1280)
```

Loops go over `items` (or `count`/`at`): `for i in 0..v.count() { item := v.at(i) ... }`;
members carry their name in `item.key`.

The reader accepts standard JSON (RFC 8259): objects, arrays, strings with all escapes
(`\n`, `\"`, `\uXXXX` including surrogate pairs, decoded to UTF-8), numbers, `true`, `false`,
`null`, nested up to 200 levels. No comments, no trailing commas. Member lookup is a linear
search, which is the fastest choice for the small objects of data files.

Memory: the tree is allocated from the arena. Strings without escapes and number texts are
views into the source text, which therefore must stay alive as long as the tree. To read a
few values and throw the tree away, parse between `mark()` and `release()`.

## Example

```
use std.asset

struct Settings { title: str, width: i64, height: i64, vsync: bool, volume: f64 }

fn load_settings(a: *Assets) -> Settings {
    text, _ := a.load("settings.ini")            // a missing file gives the defaults below
    c := config_parse(text)
    return Settings{
        title: c.get_str("title", "Untitled"),
        width: c.get_i64("video.width", 1280),
        height: c.get_i64("video.height", 720),
        vsync: c.get_bool("video.vsync", true),
        volume: c.get_f64("audio.volume", 1.0),
    }
}

fn main() {
    // set up a small asset directory (a real game ships these files)
    root := "tmp/asset_example"
    make_dir(path_join(root, "levels"))
    write_bytes(path_join(root, "settings.ini"), "title = Star Miner\n[video]\nwidth = 1920\nvsync = off\n")
    write_bytes(path_join(root, "levels/one.json"), "{\"name\": \"Asteroid Field\", \"size\": [64, 48],\n \"spawns\": [{\"kind\": \"rock\", \"at\": [3, 4]}, {\"kind\": \"ship\", \"at\": [10, 20], \"hp\": 5}]}")

    assets := assets_new(root)
    s := load_settings(&assets)
    print(s.title, s.width, s.height, s.vsync, s.volume)

    for name in list_dir(path_join(root, "levels")) {
        text, ok := assets.load(path_join("levels", name))
        level, valid := json_parse(text)
        if !ok || !valid {
            print(name, "is broken at line", json_error_line(text))
            continue
        }
        size := level.get("size")
        print(path_stem(name), path_ext(name), level.get("name").as_str("?"), size.at(0).as_i64(0), "x", size.at(1).as_i64(0))
        spawns := level.get("spawns")
        for i in 0..spawns.count() {
            sp := spawns.at(i)
            print(" ", sp.get("kind").as_str("?"), "at", sp.get("at").at(0).as_i64(0), sp.get("at").at(1).as_i64(0), "hp", sp.get("hp").as_i64(1))
        }
    }

    // hot reload: poll, and re-read when the file on disk is newer
    sleep_ms(30)
    write_bytes(path_join(root, "settings.ini"), "title = Star Miner 2\n")
    if assets.changed("settings.ini") {
        assets.reload("settings.ini")
        s = load_settings(&assets)
        print("reloaded:", s.title, s.width)
    }

    remove_file(path_join(root, "levels/one.json"))
    remove_file(path_join(root, "settings.ini"))
    remove_dir(path_join(root, "levels"))
    remove_dir(root)
}
```

Output:

```
Star Miner 1920 720 false 1.0
one json Asteroid Field 64 x 48
  rock at 3 4 hp 1
  ship at 10 20 hp 5
reloaded: Star Miner 2 1280
```
