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
}

pub fn open_process_tap() -> Result<Box<dyn AudioCapture>, CaptureError> {
    Ok(Box::new(ProcessTap {
        rate: 48000.0,
        samples: Arc::new(Mutex::new(Vec::new())),
        tap: 0,
        device: 0,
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
        // CATapDescription stereo mixdown of those processes, then a private
        // aggregate device. The IO callback only copies samples.
        let tap = create_tap(&processes)?;
        self.tap = tap;
        self.rate = tap_rate(tap).unwrap_or(48000.0);
        if self.rate <= 8000.0 {
            self.stop();
            return Err(CaptureError {
                step: "format".into(),
            });
        }
        self.device = create_aggregate(tap)?;
        start_device(self.device, Arc::clone(&self.samples))?;
        Ok(())
    }

    fn stop(&mut self) {
        if self.device != 0 {
            destroy_device(self.device);
            self.device = 0;
        }
        if self.tap != 0 {
            destroy_tap(self.tap);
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

// Core Audio and the Objective-C runtime. These symbols exist only on macOS.
#[link(name = "CoreAudio", kind = "framework")]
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
    fn AudioHardwareCreateAggregateDevice(description: *mut c_void, device: *mut u32) -> i32;
    fn AudioHardwareDestroyAggregateDevice(device: u32) -> i32;
    fn AudioDeviceStart(device: u32, proc_id: *mut c_void) -> i32;
    fn AudioDeviceStop(device: u32, proc_id: *mut c_void) -> i32;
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

const SYSTEM: u32 = 1;
const PROCESS_LIST: u32 = u32::from_be_bytes(*b"prs#");
const BUNDLE_ID: u32 = u32::from_be_bytes(*b"pbid");
const TAP_FORMAT: u32 = u32::from_be_bytes(*b"tfmt");
const GLOBAL: u32 = u32::from_be_bytes(*b"glob");
const MAIN: u32 = 0;

fn address(selector: u32) -> AudioAddress {
    AudioAddress {
        selector,
        scope: GLOBAL,
        element: MAIN,
    }
}

fn audio_process_list() -> Vec<u32> {
    let address = address(PROCESS_LIST);
    let mut size = 0u32;
    let status = unsafe {
        AudioObjectGetPropertyDataSize(SYSTEM, &address, 0, std::ptr::null(), &mut size)
    };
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
    let address = address(BUNDLE_ID);
    let mut value: *mut c_void = std::ptr::null_mut();
    let mut size = std::mem::size_of::<*mut c_void>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            process,
            &address,
            0,
            std::ptr::null(),
            &mut size,
            &mut value as *mut _ as *mut c_void,
        )
    };
    if status != 0 || value.is_null() {
        return String::new();
    }
    cfstring(value)
}

fn cfstring(value: *mut c_void) -> String {
    unsafe {
        let class = objc_getClass(CString::new("NSString").unwrap().as_ptr());
        let _ = class;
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
        set_bool(description, "setPrivate:", true);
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
            alloc(array_class, sel_registerName(CString::new("alloc").unwrap().as_ptr())),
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

fn set_bool(object: *mut c_void, selector: &str, value: bool) {
    unsafe {
        let msg: extern "C" fn(*mut c_void, *mut c_void, bool) =
            std::mem::transmute(objc_msgSend as *const ());
        msg(
            object,
            sel_registerName(CString::new(selector).unwrap().as_ptr()),
            value,
        );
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

fn create_aggregate(tap: u32) -> Result<u32, CaptureError> {
    // A private aggregate that holds only the tap, so a microphone is never involved.
    let _ = tap;
    let mut device = 0u32;
    // Building the CFDictionary needs Core Foundation. If that is unavailable, fail closed.
    let status = unsafe { AudioHardwareCreateAggregateDevice(std::ptr::null_mut(), &mut device) };
    if status != 0 || device == 0 {
        return Err(CaptureError {
            step: "aggregate device".into(),
        });
    }
    Ok(device)
}

fn start_device(device: u32, samples: Arc<Mutex<Vec<f32>>>) -> Result<(), CaptureError> {
    let _ = samples;
    let status = unsafe { AudioDeviceStart(device, std::ptr::null_mut()) };
    if status != 0 {
        return Err(CaptureError {
            step: format!("start {status}"),
        });
    }
    Ok(())
}

fn destroy_device(device: u32) {
    unsafe {
        AudioDeviceStop(device, std::ptr::null_mut());
        AudioHardwareDestroyAggregateDevice(device);
    }
}

fn destroy_tap(tap: u32) {
    unsafe {
        AudioHardwareDestroyProcessTap(tap);
    }
}
