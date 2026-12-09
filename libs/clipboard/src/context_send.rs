use hbb_common::{log, ResultType};
#[cfg(target_os = "windows")]
use std::sync::mpsc;
use std::{
    ops::Deref,
    sync::{
        atomic::{AtomicBool, Ordering},
        Mutex,
    },
};

#[cfg(not(target_os = "windows"))]
use crate::CliprdrServiceContext;
#[cfg(target_os = "windows")]
use crate::{platform::windows, ClipboardFile, CliprdrServiceContext};

const CLIPBOARD_RESPONSE_WAIT_TIMEOUT_SECS: u32 = 60;
static IS_ENABLED: AtomicBool = AtomicBool::new(false);

lazy_static::lazy_static! {
    static ref CONTEXT_SEND: ContextSend = ContextSend::default();
}

#[cfg(target_os = "windows")]
lazy_static::lazy_static! {
    static ref CLIP_FILE_WORKER: Mutex<Option<mpsc::Sender<(i32, ClipboardFile)>>> = Mutex::new(None);
}

#[derive(Default)]
pub struct ContextSend(Mutex<Option<Box<dyn CliprdrServiceContext>>>);

impl Deref for ContextSend {
    type Target = Mutex<Option<Box<dyn CliprdrServiceContext>>>;

    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl ContextSend {
    #[inline]
    pub fn is_enabled() -> bool {
        IS_ENABLED.load(Ordering::Acquire)
    }

    pub fn set_is_stopped() {
        let _res = Self::proc(|c| c.set_is_stopped().map_err(|e| e.into()));
    }

    pub fn enable(enabled: bool) {
        #[cfg(target_os = "windows")]
        let mut destroyed = false;
        {
            let mut lock = CONTEXT_SEND.lock().unwrap();
            if enabled {
                if lock.is_some() {
                    IS_ENABLED.store(true, Ordering::Release);
                    return;
                }
                match crate::create_cliprdr_context(
                    true,
                    false,
                    CLIPBOARD_RESPONSE_WAIT_TIMEOUT_SECS,
                ) {
                    Ok(context) => {
                        log::info!("clipboard context for file transfer created.");
                        *lock = Some(context);
                        IS_ENABLED.store(true, Ordering::Release);
                    }
                    Err(err) => {
                        log::error!(
                            "create clipboard context for file transfer: {}",
                            err.to_string()
                        );
                    }
                }
            } else if let Some(clp) = lock.take() {
                IS_ENABLED.store(false, Ordering::Release);
                drop(clp);
                #[cfg(target_os = "windows")]
                {
                    destroyed = true;
                }
                log::info!("clipboard context for file transfer destroyed.");
            }
        }
        #[cfg(target_os = "windows")]
        if destroyed && !Self::is_enabled() {
            let mut guard = match CLIP_FILE_WORKER.lock() {
                Ok(g) => g,
                Err(poisoned) => poisoned.into_inner(),
            };
            if !Self::is_enabled() {
                *guard = None;
            }
        }
    }

    /// make sure the clipboard context is enabled.
    pub fn make_sure_enabled() -> ResultType<()> {
        if Self::is_enabled() {
            return Ok(());
        }
        let mut lock = CONTEXT_SEND.lock().unwrap();
        if lock.is_some() {
            IS_ENABLED.store(true, Ordering::Release);
            return Ok(());
        }

        let ctx = crate::create_cliprdr_context(true, false, CLIPBOARD_RESPONSE_WAIT_TIMEOUT_SECS)?;
        *lock = Some(ctx);
        IS_ENABLED.store(true, Ordering::Release);
        log::info!("clipboard context for file transfer recreated.");
        Ok(())
    }

    #[cfg(target_os = "windows")]
    pub fn enqueue_server_clip_file(conn_id: i32, msg: ClipboardFile) {
        let mut guard = match CLIP_FILE_WORKER.lock() {
            Ok(g) => g,
            Err(poisoned) => poisoned.into_inner(),
        };
        let mut pending = Some((conn_id, msg));
        if let Some(tx) = guard.as_ref() {
            if let Some(item) = pending.take() {
                match tx.send(item) {
                    Ok(()) => return,
                    Err(mpsc::SendError(item)) => {
                        pending = Some(item);
                        *guard = None;
                    }
                }
            }
        }

        let (tx, rx) = mpsc::channel::<(i32, ClipboardFile)>();
        match std::thread::Builder::new()
            .name("cliprdr-ole-worker".to_owned())
            .spawn(move || {
                let ole_inited = unsafe { windows::wf_cliprdr_ole_init() != 0 };
                while let Ok((cid, clip_msg)) = rx.recv() {
                    if let Err(err) =
                        Self::proc(|c| c.server_clip_file(cid, clip_msg).map_err(|e| e.into()))
                    {
                        log::error!("server_clip_file failed: {}", err);
                    }
                }
                if ole_inited {
                    unsafe { windows::wf_cliprdr_ole_uninit() };
                }
            }) {
            Ok(_) => {
                if let Some(item) = pending {
                    if let Err(err) = tx.send(item) {
                        log::error!("failed to enqueue clipboard file message: {}", err);
                        return;
                    }
                }
                *guard = Some(tx);
            }
            Err(err) => {
                log::error!("failed to spawn cliprdr-ole-worker thread: {}", err);
            }
        }
    }

    pub fn proc<F: FnOnce(&mut Box<dyn CliprdrServiceContext>) -> ResultType<()>>(
        f: F,
    ) -> ResultType<()> {
        let mut lock = CONTEXT_SEND.lock().unwrap();
        match lock.as_mut() {
            Some(context) => f(context),
            None => Ok(()),
        }
    }
}
