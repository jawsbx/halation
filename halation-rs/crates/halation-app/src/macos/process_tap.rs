use crate::capture::{AudioCapture, CaptureError, CaptureKind};
use std::ffi::{c_void, CString};
use std::sync::{Arc, Mutex};

/// Core Audio process tap of `com.spotify.client*`.
/// Copies samples into memory only. Never saves audio.
pub struct ProcessTap {
    rate: f64,
    samples: Arc<Mutex<Vec<f32>>>,
    tap: u32,
    device: u32,
    proc_id: *mut c_void,
}

unsafe impl Send for ProcessTap {}

pub fn open_process_tap() -> Result<Box<dyn AudioCapture>, CaptureError> {
    Ok(Box::new(ProcessTap {
        rate: 48000.0,
        samples: Arc::new(Mutex::new(Vec::new())),
        tap: 0,
        device: 0,
        proc_id: std::ptr::null_mut(),
    }))
}

impl AudioCapture for ProcessTap {
    fn start(&mut self) -> Result<(), CaptureError> {
        let processes = spotify_processes();
        if processes.is_empty() {
            return Err(CaptureError {
                step: "spotify process".into(),
            });
        }
        let tap = create_tap(&processes)?;
        self.tap = tap;
        self.rate = tap_rate(tap).unwrap_or(48000.0);
        if self.rate <= 8000.0 {
            self.stop();
            return Err(CaptureError {
                step: "format".into(),
            });
        }
        let uid = tap_uid(tap).ok_or(CaptureError {
            step: "tap uid".into(),
        })?;
        self.device = create_aggregate(&uid)?;
        self.proc_id = start_device(self.device, Arc::clone(&self.samples))?;
        Ok(())
    }

    fn stop(&mut self) {
        if self.device != 0 {
            unsafe {
                if !self.proc_id.is_null() {
                    AudioDeviceStop(self.device, self.proc_id);
                    AudioDeviceDestroyIOProcID(self.device, self.proc_id);
                }
                AudioHardwareDestroyAggregateDevice(self.device);
            }
            self.device = 0;
            self.proc_id = std::ptr::null_mut();
        }
        if self.tap != 0 {
            unsafe {
                AudioHardwareDestroyProcessTap(self.tap);
            }
            self.tap = 0;
        }
    }

    fn take_samples(&mut self) -> Vec<f32> {
        std::mem::take(&mut *self.samples.lock().unwrap())
    }

    fn sample_rate(&self) -> f64 {
        self.rate
    }

    fn kind(&self) -> CaptureKind {
        CaptureKind::SpotifyProcess
    }
}

impl Drop for ProcessTap {
    fn drop(&mut self) {
        self.stop();
    }
}

fn spotify_processes() -> Vec<u32> {
    audio_process_list()
        .into_iter()
        .filter(|id| process_bundle(*id).starts_with("com.spotify.client"))
        .collect()
}

#[link(name = "CoreAudio", kind = "framework")]
#[link(name = "CoreFoundation", kind = "framework")]
#[link(name = "objc")]
extern "C" {
    fn AudioObjectGetPropertyDataSize(
        object: u32,
        address: *const AudioAddress,
        qualifier_size: u32,
        qualifier: *const c_void,
        size: *mut u32,
    ) -> i32;
    fn AudioObjectGetPropertyData(
        object: u32,
        address: *const AudioAddress,
        qualifier_size: u32,
        qualifier: *const c_void,
        size: *mut u32,
        data: *mut c_void,
    ) -> i32;
    fn AudioHardwareCreateProcessTap(description: *mut c_void, tap: *mut u32) -> i32;
    fn AudioHardwareDestroyProcessTap(tap: u32) -> i32;
    fn AudioHardwareCreateAggregateDevice(description: *const c_void, device: *mut u32) -> i32;
    fn AudioHardwareDestroyAggregateDevice(device: u32) -> i32;
    fn AudioDeviceCreateIOProcID(
        device: u32,
        callback: extern "C" fn(
            u32,
            *const c_void,
            *const AudioBufferList,
            *const c_void,
            *mut AudioBufferList,
            *const c_void,
            *mut c_void,
        ) -> i32,
        client: *mut c_void,
        proc_id: *mut *mut c_void,
    ) -> i32;
    fn AudioDeviceDestroyIOProcID(device: u32, proc_id: *mut c_void) -> i32;
    fn AudioDeviceStart(device: u32, proc_id: *mut c_void) -> i32;
    fn AudioDeviceStop(device: u32, proc_id: *mut c_void) -> i32;
    fn CFStringCreateWithCString(alloc: *const c_void, text: *const i8, encoding: u32) -> *mut c_void;
    fn CFDictionaryCreateMutable(
        alloc: *const c_void,
        capacity: isize,
        keys: *const c_void,
        values: *const c_void,
    ) -> *mut c_void;
    fn CFDictionarySetValue(dict: *mut c_void, key: *const c_void, value: *const c_void);
    fn CFArrayCreateMutable(alloc: *const c_void, capacity: isize, callbacks: *const c_void) -> *mut c_void;
    fn CFArrayAppendValue(array: *mut c_void, value: *const c_void);
    fn CFNumberCreate(alloc: *const c_void, kind: isize, value: *const c_void) -> *mut c_void;
    fn CFRelease(value: *const c_void);
    fn objc_getClass(name: *const i8) -> *mut c_void;
    fn sel_registerName(name: *const i8) -> *mut c_void;
    fn objc_msgSend();
}

#[repr(C)]
struct AudioAddress {
    selector: u32,
    scope: u32,
    element: u32,
}

#[repr(C)]
struct AudioBuffer {
    channels: u32,
    bytes: u32,
    data: *mut f32,
}

#[repr(C)]
struct AudioBufferList {
    count: u32,
    buffers: [AudioBuffer; 1],
}

const SYSTEM: u32 = 1;
const PROCESS_LIST: u32 = u32::from_be_bytes(*b"prs#");
const BUNDLE_ID: u32 = u32::from_be_bytes(*b"pbid");
const TAP_FORMAT: u32 = u32::from_be_bytes(*b"tfmt");
const TAP_UID: u32 = u32::from_be_bytes(*b"tuid");
const GLOBAL: u32 = u32::from_be_bytes(*b"glob");
const UTF8: u32 = 0x0800_0100;
const NUMBER_SINT32: isize = 3;

fn address(selector: u32) -> AudioAddress {
    AudioAddress {
        selector,
        scope: GLOBAL,
        element: 0,
    }
}

fn audio_process_list() -> Vec<u32> {
    let address = address(PROCESS_LIST);
    let mut size = 0u32;
    let status =
        unsafe { AudioObjectGetPropertyDataSize(SYSTEM, &address, 0, std::ptr::null(), &mut size) };
    if status != 0 || size == 0 {
        return Vec::new();
    }
    let mut ids = vec![0u32; size as usize / 4];
    let status = unsafe {
        AudioObjectGetPropertyData(
            SYSTEM,
            &address,
            0,
            std::ptr::null(),
            &mut size,
            ids.as_mut_ptr() as *mut c_void,
        )
    };
    if status != 0 {
        Vec::new()
    } else {
        ids
    }
}

fn process_bundle(process: u32) -> String {
    cf_property(process, BUNDLE_ID).unwrap_or_default()
}

fn tap_uid(tap: u32) -> Option<String> {
    cf_property(tap, TAP_UID)
}

fn cf_property(object: u32, selector: u32) -> Option<String> {
    let address = address(selector);
    let mut value: *mut c_void = std::ptr::null_mut();
    let mut size = std::mem::size_of::<*mut c_void>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            object,
            &address,
            0,
            std::ptr::null(),
            &mut size,
            &mut value as *mut _ as *mut c_void,
        )
    };
    if status != 0 || value.is_null() {
        None
    } else {
        Some(cfstring(value))
    }
}

fn cfstring(value: *mut c_void) -> String {
    unsafe {
        let sel = sel_registerName(CString::new("UTF8String").unwrap().as_ptr());
        let msg: extern "C" fn(*mut c_void, *mut c_void) -> *const i8 =
            std::mem::transmute(objc_msgSend as *const ());
        let ptr = msg(value, sel);
        if ptr.is_null() {
            String::new()
        } else {
            std::ffi::CStr::from_ptr(ptr).to_string_lossy().into_owned()
        }
    }
}

fn create_tap(processes: &[u32]) -> Result<u32, CaptureError> {
    unsafe {
        let class = objc_getClass(CString::new("CATapDescription").unwrap().as_ptr());
        if class.is_null() {
            return Err(CaptureError {
                step: "CATapDescription".into(),
            });
        }
        let alloc: extern "C" fn(*mut c_void, *mut c_void) -> *mut c_void =
            std::mem::transmute(objc_msgSend as *const ());
        let allocated = alloc(class, sel_registerName(CString::new("alloc").unwrap().as_ptr()));
        let numbers = nsarray_of_numbers(processes);
        let init: extern "C" fn(*mut c_void, *mut c_void, *mut c_void) -> *mut c_void =
            std::mem::transmute(objc_msgSend as *const ());
        let description = init(
            allocated,
            sel_registerName(CString::new("initStereoMixdownOfProcesses:").unwrap().as_ptr()),
            numbers,
        );
        if description.is_null() {
            return Err(CaptureError {
                step: "tap description".into(),
            });
        }
        let set_private: extern "C" fn(*mut c_void, *mut c_void, bool) =
            std::mem::transmute(objc_msgSend as *const ());
        set_private(
            description,
            sel_registerName(CString::new("setPrivate:").unwrap().as_ptr()),
            true,
        );
        let mut tap = 0u32;
        let status = AudioHardwareCreateProcessTap(description, &mut tap);
        if status != 0 {
            return Err(CaptureError {
                step: format!("tap {status}"),
            });
        }
        Ok(tap)
    }
}

fn nsarray_of_numbers(processes: &[u32]) -> *mut c_void {
    unsafe {
        let number_class = objc_getClass(CString::new("NSNumber").unwrap().as_ptr());
        let array_class = objc_getClass(CString::new("NSMutableArray").unwrap().as_ptr());
        let alloc: extern "C" fn(*mut c_void, *mut c_void) -> *mut c_void =
            std::mem::transmute(objc_msgSend as *const ());
        let init: extern "C" fn(*mut c_void, *mut c_void) -> *mut c_void =
            std::mem::transmute(objc_msgSend as *const ());
        let array = init(
            alloc(
                array_class,
                sel_registerName(CString::new("alloc").unwrap().as_ptr()),
            ),
            sel_registerName(CString::new("init").unwrap().as_ptr()),
        );
        let add: extern "C" fn(*mut c_void, *mut c_void, *mut c_void) =
            std::mem::transmute(objc_msgSend as *const ());
        let with_uint: extern "C" fn(*mut c_void, *mut c_void, u32) -> *mut c_void =
            std::mem::transmute(objc_msgSend as *const ());
        for process in processes {
            let number = with_uint(
                number_class,
                sel_registerName(CString::new("numberWithUnsignedInt:").unwrap().as_ptr()),
                *process,
            );
            add(
                array,
                sel_registerName(CString::new("addObject:").unwrap().as_ptr()),
                number,
            );
        }
        array
    }
}

fn tap_rate(tap: u32) -> Option<f64> {
    #[repr(C)]
    struct Format {
        sample_rate: f64,
        format_id: u32,
        flags: u32,
        bytes_per_packet: u32,
        frames_per_packet: u32,
        bytes_per_frame: u32,
        channels: u32,
        bits: u32,
        reserved: u32,
    }
    let address = address(TAP_FORMAT);
    let mut format = Format {
        sample_rate: 0.0,
        format_id: 0,
        flags: 0,
        bytes_per_packet: 0,
        frames_per_packet: 0,
        bytes_per_frame: 0,
        channels: 0,
        bits: 0,
        reserved: 0,
    };
    let mut size = std::mem::size_of::<Format>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            tap,
            &address,
            0,
            std::ptr::null(),
            &mut size,
            &mut format as *mut _ as *mut c_void,
        )
    };
    if status == 0 {
        Some(format.sample_rate)
    } else {
        None
    }
}

fn cfstr(text: &str) -> *mut c_void {
    let c = CString::new(text).unwrap();
    unsafe { CFStringCreateWithCString(std::ptr::null(), c.as_ptr(), UTF8) }
}

fn create_aggregate(tap_uid: &str) -> Result<u32, CaptureError> {
    unsafe {
        let dict = CFDictionaryCreateMutable(std::ptr::null(), 0, std::ptr::null(), std::ptr::null());
        let name = cfstr("Halation");
        let uid = cfstr(&format!("local.halation.tap.{}", tap_uid));
        let private = {
            let yes: i32 = 1;
            CFNumberCreate(std::ptr::null(), NUMBER_SINT32, &yes as *const _ as *const c_void)
        };
        let taps = CFArrayCreateMutable(std::ptr::null(), 0, std::ptr::null());
        let sub = CFDictionaryCreateMutable(std::ptr::null(), 0, std::ptr::null(), std::ptr::null());
        let sub_uid = cfstr(tap_uid);
        CFDictionarySetValue(sub, cfstr("uid") as *const c_void, sub_uid as *const c_void);
        CFArrayAppendValue(taps, sub as *const c_void);
        CFDictionarySetValue(dict, cfstr("name") as *const c_void, name as *const c_void);
        CFDictionarySetValue(dict, cfstr("uid") as *const c_void, uid as *const c_void);
        CFDictionarySetValue(dict, cfstr("private") as *const c_void, private as *const c_void);
        CFDictionarySetValue(dict, cfstr("taps") as *const c_void, taps as *const c_void);
        let mut device = 0u32;
        let status = AudioHardwareCreateAggregateDevice(dict as *const c_void, &mut device);
        CFRelease(dict);
        if status != 0 || device == 0 {
            return Err(CaptureError {
                step: format!("aggregate {status}"),
            });
        }
        Ok(device)
    }
}

extern "C" fn copy_samples(
    _device: u32,
    _now: *const c_void,
    input: *const AudioBufferList,
    _input_time: *const c_void,
    _output: *mut AudioBufferList,
    _output_time: *const c_void,
    client: *mut c_void,
) -> i32 {
    if input.is_null() || client.is_null() {
        return 0;
    }
    let samples = unsafe { &*(client as *const Mutex<Vec<f32>>) };
    let list = unsafe { &*input };
    if list.count == 0 {
        return 0;
    }
    let buffer = &list.buffers[0];
    if buffer.data.is_null() || buffer.channels == 0 {
        return 0;
    }
    let frames = (buffer.bytes / 4 / buffer.channels) as usize;
    let channels = buffer.channels as usize;
    let mut mixed = Vec::with_capacity(frames);
    for frame in 0..frames {
        let mut sum = 0.0;
        for channel in 0..channels {
            sum += unsafe { *buffer.data.add(frame * channels + channel) };
        }
        mixed.push(sum / channels as f32);
    }
    if let Ok(mut guard) = samples.lock() {
        guard.extend(mixed);
        if guard.len() > 48000 {
            let extra = guard.len() - 48000;
            guard.drain(0..extra);
        }
    }
    0
}

fn start_device(device: u32, samples: Arc<Mutex<Vec<f32>>>) -> Result<*mut c_void, CaptureError> {
    let client = Arc::into_raw(samples) as *mut c_void;
    let mut proc_id = std::ptr::null_mut();
    let status = unsafe { AudioDeviceCreateIOProcID(device, copy_samples, client, &mut proc_id) };
    if status != 0 {
        return Err(CaptureError {
            step: format!("callback {status}"),
        });
    }
    let status = unsafe { AudioDeviceStart(device, proc_id) };
    if status != 0 {
        return Err(CaptureError {
            step: format!("start {status}"),
        });
    }
    Ok(proc_id)
}
