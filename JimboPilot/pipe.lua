-- The library in pipe/, which runs a package without holding up a frame.
local folder = ...
local ffi = require('ffi')
local name = 'jimbopilot_pipe'
ffi.cdef[[
void* jimbopilot_launch(const char* folder, const char* const* argv, size_t argc, const char* log);
bool jimbopilot_send(void* pipe, const char* data, size_t size);
int jimbopilot_poll(void* pipe, const char** data);
void jimbopilot_stop(void* pipe);
]]
local pipe = {}
local lib
local data = ffi.new('const char*[1]')
local ended = {[-2]='closed', [-3]='overlong', [-4]='failed'}

local function open()
    if jit.os ~= 'Windows' then return ffi.load(folder..'lib'..name..'.so') end
    -- ffi.load reads a path in the system's code page. Load the file by its real
    -- name first; after that the bare name finds the loaded library.
    ffi.cdef[[
    int MultiByteToWideChar(unsigned int, unsigned long, const char*, int, wchar_t*, int);
    void* LoadLibraryW(const wchar_t*);
    ]]
    local path = folder..name..'.dll'
    local wide = ffi.new('wchar_t[?]', #path+1)
    ffi.C.MultiByteToWideChar(65001, 0, path, -1, wide, #path+1)
    assert(ffi.C.LoadLibraryW(wide) ~= nil)
    return ffi.load(name)
end

function pipe.load()
    if not lib then
        local ok, found = pcall(open)
        lib = ok and found or nil
    end
    return lib ~= nil
end

function pipe.launch(root, entry, log)
    local argv = ffi.new('const char*[?]', #entry, entry)
    -- A restart of the game inside its process closes Lua without a word.
    return ffi.gc(lib.jimbopilot_launch(root, argv, #entry, log), lib.jimbopilot_stop)
end

function pipe.send(handle, line)
    return lib.jimbopilot_send(handle, line, #line)
end

-- The next line, or nil and, once the package has ended, how.
function pipe.poll(handle)
    local n = lib.jimbopilot_poll(handle, data)
    if n >= 0 then return ffi.string(data[0], n) end
    return nil, ended[n]
end

function pipe.stop(handle)
    lib.jimbopilot_stop(ffi.gc(handle, nil))
end

return pipe
