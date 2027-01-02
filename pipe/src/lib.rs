//! Runs one inference package for the game. No call from the game thread waits for a pipe or a process.
use std::{
    ffi::{c_char, CStr},
    fs::File,
    io::{BufRead, BufReader, Read, Write},
    path::Path,
    process::{ChildStdin, ChildStdout, Command, Stdio},
    slice,
    sync::{
        mpsc::{sync_channel, Receiver, SyncSender, TryRecvError},
        Arc, Mutex,
    },
    thread,
};

/// The longest line either side may send, without its line feed.
const LINE: usize = 1 << 20;

const EMPTY: i32 = -1;
const CLOSED: i32 = -2;
const OVERLONG: i32 = -3;
const FAILED: i32 = -4;

enum Event {
    Line(Vec<u8>),
    Overlong,
    Failed,
}

enum State {
    Starting,
    Running(Group),
    Stopped,
}

pub struct Pipe {
    lines: SyncSender<Vec<u8>>,
    events: Receiver<Event>,
    state: Arc<Mutex<State>>,
    line: Vec<u8>,
}

/// Every process of one package. They end with `kill`, and also when the game ends in whatever way.
#[cfg(unix)]
struct Group(std::process::Child);

#[cfg(unix)]
impl Group {
    fn spawn(command: &mut Command) -> std::io::Result<(std::process::Child, Self)> {
        use std::os::unix::process::CommandExt;
        // The guard leads the group before the package joins it. Only the game holds the other end of its input,
        // so that input ends with the game. Until it is reaped, nothing else can get the number of the group.
        let guard = Command::new("/bin/sh")
            .args(["-c", "read _; kill -9 0"])
            .env_remove("LD_PRELOAD")
            .env_remove("LD_LIBRARY_PATH")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .spawn()?;
        let group = Group(guard);
        // Lovely is preloaded into the game and must not follow into the package.
        command.env_remove("LD_PRELOAD").env_remove("LD_LIBRARY_PATH").process_group(group.0.id() as i32);
        match command.spawn() {
            Ok(child) => Ok((child, group)),
            Err(e) => {
                group.end();
                Err(e)
            }
        }
    }

    fn kill(&self) {
        unsafe { libc::killpg(self.0.id() as i32, libc::SIGKILL) };
    }

    fn end(mut self) {
        self.kill();
        let _ = self.0.wait();
    }
}

#[cfg(windows)]
struct Group(std::os::windows::io::OwnedHandle);

#[cfg(windows)]
impl Group {
    fn spawn(command: &mut Command) -> std::io::Result<(std::process::Child, Self)> {
        use std::{
            io::Error,
            mem::size_of_val,
            os::windows::{
                io::{AsRawHandle, FromRawHandle, OwnedHandle},
                process::CommandExt,
            },
            ptr::null,
        };
        use windows_sys::Win32::System::{
            JobObjects::{
                AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation, SetInformationJobObject,
                JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
            },
            Threading::CREATE_NO_WINDOW,
        };
        // Only the game holds the job, so the system closes it with the game and ends everything in it.
        let job = unsafe { CreateJobObjectW(null(), null()) };
        if job.is_null() {
            return Err(Error::last_os_error());
        }
        let group = Group(unsafe { OwnedHandle::from_raw_handle(job) });
        let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        let size = size_of_val(&limits) as u32;
        if unsafe { SetInformationJobObject(job, JobObjectExtendedLimitInformation, (&raw const limits).cast(), size) } == 0 {
            return Err(Error::last_os_error());
        }
        // Not suspended: if the game ended right here, a suspended process would stay forever, while a running
        // one finds its input closed.
        let mut child = command.creation_flags(CREATE_NO_WINDOW).spawn()?;
        if unsafe { AssignProcessToJobObject(job, child.as_raw_handle()) } == 0 {
            let e = Error::last_os_error();
            let _ = child.kill();
            return Err(e);
        }
        Ok((child, group))
    }

    fn kill(&self) {
        use std::os::windows::io::AsRawHandle;
        unsafe { windows_sys::Win32::System::JobObjects::TerminateJobObject(self.0.as_raw_handle(), 1) };
    }

    fn end(self) {
        self.kill();
    }
}

fn write(mut input: ChildStdin, lines: Receiver<Vec<u8>>) {
    // A package that has gone must fail this write, not end the game with a signal.
    #[cfg(unix)]
    unsafe {
        let mut set = std::mem::zeroed();
        libc::sigemptyset(&mut set);
        libc::sigaddset(&mut set, libc::SIGPIPE);
        libc::pthread_sigmask(libc::SIG_BLOCK, &set, std::ptr::null_mut());
    }
    for line in lines {
        if input.write_all(&line).is_err() {
            break;
        }
    }
}

fn read(output: ChildStdout, events: SyncSender<Event>) {
    let mut output = BufReader::new(output);
    loop {
        let mut line = Vec::new();
        let read = output.by_ref().take(LINE as u64 + 1).read_until(b'\n', &mut line);
        let event = if read.is_ok() && line.last() == Some(&b'\n') {
            line.pop();
            Event::Line(line)
        } else if line.len() > LINE {
            Event::Overlong
        } else {
            return;
        };
        let last = matches!(event, Event::Overlong);
        if events.send(event).is_err() || last {
            return;
        }
    }
}

fn run(mut command: Command, state: &Mutex<State>, lines: Receiver<Vec<u8>>, events: SyncSender<Event>) {
    let Ok((mut child, group)) = Group::spawn(&mut command) else {
        let _ = events.send(Event::Failed);
        return;
    };
    let input = child.stdin.take().unwrap();
    let output = child.stdout.take().unwrap();
    {
        let mut state = state.lock().unwrap();
        if matches!(*state, State::Stopped) {
            group.kill();
        }
        *state = State::Running(group);
    }
    thread::spawn(move || write(input, lines));
    thread::spawn(move || read(output, events));
    let _ = child.wait();
    // Its children may live on and hold the output open. The reader sees the end once they are gone, too.
    let last = std::mem::replace(&mut *state.lock().unwrap(), State::Stopped);
    if let State::Running(group) = last {
        group.end();
    }
}

unsafe fn text(s: *const c_char) -> String {
    CStr::from_ptr(s).to_string_lossy().into_owned()
}

/// Starts `argv` in `folder`; the program is relative to it. Errors go to the file `log`, begun anew.
///
/// # Safety
/// All strings are valid and end with a zero; `argv` holds `argc` of them, at least one.
#[no_mangle]
pub unsafe extern "C" fn jimbopilot_launch(
    folder: *const c_char,
    argv: *const *const c_char,
    argc: usize,
    log: *const c_char,
) -> *mut Pipe {
    let folder = text(folder);
    let argv = slice::from_raw_parts(argv, argc);
    let mut command = Command::new(Path::new(&folder).join(text(argv[0])));
    command.args(argv[1..].iter().map(|s| text(*s))).current_dir(&folder).stdin(Stdio::piped()).stdout(Stdio::piped());
    let log = text(log);
    let (lines, outgoing) = sync_channel(8);
    let (incoming, events) = sync_channel(32);
    let state = Arc::new(Mutex::new(State::Starting));
    let shared = state.clone();
    // Without a thread both channels are closed, which reads as a package that has ended.
    let _ = thread::Builder::new().spawn(move || {
        command.stderr(File::create(log).map_or_else(|_| Stdio::null(), Stdio::from));
        run(command, &shared, outgoing, incoming)
    });
    Box::into_raw(Box::new(Pipe { lines, events, state, line: Vec::new() }))
}

/// Queues one line. False if the package has ended or stopped reading.
///
/// # Safety
/// `pipe` comes from `jimbopilot_launch` and was not stopped; `data` holds `size` bytes.
#[no_mangle]
pub unsafe extern "C" fn jimbopilot_send(pipe: *mut Pipe, data: *const u8, size: usize) -> bool {
    let mut line = Vec::with_capacity(size + 1);
    line.extend_from_slice(slice::from_raw_parts(data, size));
    line.push(b'\n');
    (*pipe).lines.try_send(line).is_ok()
}

/// The length of the next line, with `data` set to it until the next call; or one of the negative codes.
///
/// # Safety
/// `pipe` comes from `jimbopilot_launch` and was not stopped.
#[no_mangle]
pub unsafe extern "C" fn jimbopilot_poll(pipe: *mut Pipe, data: *mut *const u8) -> i32 {
    let pipe = &mut *pipe;
    match pipe.events.try_recv() {
        Ok(Event::Line(line)) => {
            pipe.line = line;
            *data = pipe.line.as_ptr();
            pipe.line.len() as i32
        }
        Ok(Event::Overlong) => OVERLONG,
        Ok(Event::Failed) => FAILED,
        Err(TryRecvError::Empty) => EMPTY,
        Err(TryRecvError::Disconnected) => CLOSED,
    }
}

/// Ends the package with all its processes. Nothing it sent can be read any more.
///
/// # Safety
/// `pipe` comes from `jimbopilot_launch` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn jimbopilot_stop(pipe: *mut Pipe) {
    let pipe = Box::from_raw(pipe);
    let mut state = pipe.state.lock().unwrap();
    match &*state {
        State::Starting => *state = State::Stopped,
        State::Running(group) => group.kill(),
        State::Stopped => {}
    }
}
