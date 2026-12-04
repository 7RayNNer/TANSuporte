use clipboard::ClipboardFile;
use hbb_common::serde_json;
use std::{
    collections::HashMap,
    time::{Duration, Instant},
};

const FILECONTENTS_SIZE: i32 = 1;
const FILECONTENTS_RANGE: i32 = 2;
const CB_RESPONSE_OK: i32 = 1;
const FILEDESCRIPTORW_SIZE: usize = 592;
const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
const EMIT_INTERVAL: Duration = Duration::from_millis(150);
const IDLE_COMPLETE_SECS: u64 = 4;
const PENDING_TIMEOUT_SECS: u64 = 65;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClipFileEntry {
    pub name: String,
    pub size: u64,
    pub is_dir: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransferDirection {
    Send,
    Recv,
}

impl TransferDirection {
    fn as_str(self) -> &'static str {
        match self {
            TransferDirection::Send => "send",
            TransferDirection::Recv => "recv",
        }
    }
}

#[derive(Clone, Debug)]
struct PendingRequest {
    direction: TransferDirection,
    list_index: usize,
    dw_flags: i32,
    created_at: Instant,
}

#[derive(Default)]
struct DirectionBatch {
    files: Vec<ClipFileEntry>,
    transferred: Vec<u64>,
}

impl DirectionBatch {
    fn reset(&mut self, files: Vec<ClipFileEntry>) {
        let len = files.len();
        self.files = files;
        self.transferred = vec![0; len];
    }

    fn total_bytes(&self) -> u64 {
        self.files.iter().map(|f| f.size).sum()
    }

    fn total_transferred(&self) -> u64 {
        self.transferred.iter().sum()
    }

    fn file_name(&self, idx: usize) -> &str {
        self.files
            .get(idx)
            .map(|f| f.name.as_str())
            .unwrap_or("Arquivos")
    }

    fn non_dir_count(&self) -> usize {
        self.files.iter().filter(|f| !f.is_dir).count().max(self.files.len())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum ActiveState {
    Idle,
    Active,
    Done,
    Error,
    Cancelled,
}

pub struct ClipboardFileProgressTracker {
    outgoing_fgd_id: Option<i32>,
    incoming_fgd_id: Option<i32>,
    pending_send_fgd: bool,
    pending_recv_fgd: bool,
    send_cancelled: bool,
    send_batch: DirectionBatch,
    recv_batch: DirectionBatch,
    pending: HashMap<i32, PendingRequest>,
    state: ActiveState,
    active_dir: TransferDirection,
    active_index: usize,
    untracked_transferred: u64,
    error_msg: String,
    last_activity: Option<Instant>,
    last_emit: Option<Instant>,
    speed_window_start: Option<Instant>,
    speed_window_bytes: u64,
    last_speed_bps: u64,
}

impl Default for ClipboardFileProgressTracker {
    fn default() -> Self {
        Self {
            outgoing_fgd_id: None,
            incoming_fgd_id: None,
            pending_send_fgd: false,
            pending_recv_fgd: false,
            send_cancelled: false,
            send_batch: DirectionBatch::default(),
            recv_batch: DirectionBatch::default(),
            pending: HashMap::new(),
            state: ActiveState::Idle,
            active_dir: TransferDirection::Send,
            active_index: 0,
            untracked_transferred: 0,
            error_msg: String::new(),
            last_activity: None,
            last_emit: None,
            speed_window_start: None,
            speed_window_bytes: 0,
            last_speed_bps: 0,
        }
    }
}

impl ClipboardFileProgressTracker {
    pub fn on_outgoing(&mut self, clip: &ClipboardFile) -> Option<String> {
        match clip {
            ClipboardFile::FormatList { format_list } => {
                self.outgoing_fgd_id = find_fgd_format_id(format_list);
                self.send_cancelled = false;
                self.pending_send_fgd = false;
                None
            }
            ClipboardFile::FormatDataRequest {
                requested_format_id,
            } => {
                if self.incoming_fgd_id == Some(*requested_format_id) {
                    self.pending_recv_fgd = true;
                }
                None
            }
            ClipboardFile::FormatDataResponse {
                msg_flags,
                format_data,
            } => {
                if self.pending_send_fgd {
                    self.pending_send_fgd = false;
                    if *msg_flags == CB_RESPONSE_OK {
                        if let Some(files) = parse_file_group_descriptor_w(format_data) {
                            self.send_batch.reset(files);
                            self.send_cancelled = false;
                        }
                    }
                }
                None
            }
            ClipboardFile::FileContentsRequest {
                stream_id,
                list_index,
                dw_flags,
                ..
            } => {
                let idx = (*list_index).max(0) as usize;
                self.pending.insert(
                    *stream_id,
                    PendingRequest {
                        direction: TransferDirection::Recv,
                        list_index: idx,
                        dw_flags: *dw_flags,
                        created_at: Instant::now(),
                    },
                );
                if *dw_flags == FILECONTENTS_RANGE {
                    let changed_file =
                        self.state != ActiveState::Active || self.active_index != idx || self.active_dir != TransferDirection::Recv;
                    self.begin_transfer(TransferDirection::Recv, idx);
                    if changed_file || self.should_emit() {
                        return Some(self.build_json());
                    }
                }
                None
            }
            ClipboardFile::FileContentsResponse {
                msg_flags,
                stream_id,
                requested_data,
            } => self.handle_contents_response(TransferDirection::Send, *msg_flags, *stream_id, requested_data),
            _ => None,
        }
    }

    pub fn on_incoming(
        &mut self,
        clip: &ClipboardFile,
    ) -> (bool, Option<ClipboardFile>, Option<String>) {
        match clip {
            ClipboardFile::FormatList { format_list } => {
                self.incoming_fgd_id = find_fgd_format_id(format_list);
                self.pending_recv_fgd = false;
                (false, None, None)
            }
            ClipboardFile::FormatDataRequest {
                requested_format_id,
            } => {
                if self.outgoing_fgd_id == Some(*requested_format_id) {
                    self.pending_send_fgd = true;
                    self.send_cancelled = false;
                }
                (false, None, None)
            }
            ClipboardFile::FormatDataResponse {
                msg_flags,
                format_data,
            } => {
                if self.pending_recv_fgd {
                    self.pending_recv_fgd = false;
                    if *msg_flags == CB_RESPONSE_OK {
                        if let Some(files) = parse_file_group_descriptor_w(format_data) {
                            self.recv_batch.reset(files);
                        }
                    }
                }
                (false, None, None)
            }
            ClipboardFile::FileContentsRequest {
                stream_id,
                list_index,
                dw_flags,
                ..
            } => {
                if self.send_cancelled {
                    return (
                        true,
                        Some(ClipboardFile::FileContentsResponse {
                            msg_flags: 2,
                            stream_id: *stream_id,
                            requested_data: Vec::new(),
                        }),
                        None,
                    );
                }
                let idx = (*list_index).max(0) as usize;
                self.pending.insert(
                    *stream_id,
                    PendingRequest {
                        direction: TransferDirection::Send,
                        list_index: idx,
                        dw_flags: *dw_flags,
                        created_at: Instant::now(),
                    },
                );
                if *dw_flags == FILECONTENTS_RANGE {
                    let changed_file =
                        self.state != ActiveState::Active || self.active_index != idx || self.active_dir != TransferDirection::Send;
                    self.begin_transfer(TransferDirection::Send, idx);
                    if changed_file || self.should_emit() {
                        return (false, None, Some(self.build_json()));
                    }
                }
                (false, None, None)
            }
            ClipboardFile::FileContentsResponse {
                msg_flags,
                stream_id,
                requested_data,
            } => (
                false,
                None,
                self.handle_contents_response(
                    TransferDirection::Recv,
                    *msg_flags,
                    *stream_id,
                    requested_data,
                ),
            ),
            _ => (false, None, None),
        }
    }

    pub fn on_notify_timeout(&mut self) -> Option<String> {
        if self.state == ActiveState::Active {
            self.state = ActiveState::Error;
            self.error_msg = "Tempo esgotado na transferência".to_owned();
            self.pending.clear();
            self.last_speed_bps = 0;
            return Some(self.build_json());
        }
        None
    }

    pub fn cancel(&mut self) -> (bool, Vec<ClipboardFile>, Option<String>) {
        if self.state != ActiveState::Active {
            return (false, Vec::new(), None);
        }
        let dir = self.active_dir;
        self.state = ActiveState::Cancelled;
        self.error_msg.clear();
        self.last_speed_bps = 0;

        let mut replies = Vec::new();
        let stop_local = dir == TransferDirection::Recv;
        if dir == TransferDirection::Send {
            self.send_cancelled = true;
            let pending_ids: Vec<i32> = self
                .pending
                .iter()
                .filter(|(_, req)| req.direction == TransferDirection::Send)
                .map(|(id, _)| *id)
                .collect();
            for stream_id in pending_ids {
                replies.push(ClipboardFile::FileContentsResponse {
                    msg_flags: 2,
                    stream_id,
                    requested_data: Vec::new(),
                });
            }
            replies.push(ClipboardFile::TryEmpty);
        }
        self.pending.retain(|_, req| req.direction != dir);
        (stop_local, replies, Some(self.build_json()))
    }

    pub fn tick(&mut self) -> Option<String> {
        if self.state != ActiveState::Active {
            return None;
        }
        let now = Instant::now();
        let dir = self.active_dir;
        let has_pending_for_dir = self.pending.values().any(|r| r.direction == dir);
        if has_pending_for_dir {
            let timed_out = self
                .pending
                .values()
                .any(|r| r.direction == dir && now.duration_since(r.created_at) >= Duration::from_secs(PENDING_TIMEOUT_SECS));
            if timed_out {
                self.state = ActiveState::Error;
                self.error_msg = "Tempo esgotado aguardando resposta".to_owned();
                self.pending.retain(|_, r| r.direction != dir);
                self.last_speed_bps = 0;
                return Some(self.build_json());
            }
            return None;
        }

        if let Some(last) = self.last_activity {
            if now.duration_since(last) >= Duration::from_secs(IDLE_COMPLETE_SECS) {
                self.state = ActiveState::Done;
                self.last_speed_bps = 0;
                return Some(self.build_json());
            }
        }
        None
    }

    pub fn reset(&mut self) -> Option<String> {
        let was_visible = self.state != ActiveState::Idle;
        *self = Self::default();
        if was_visible {
            Some(self.build_json())
        } else {
            None
        }
    }

    fn begin_transfer(&mut self, dir: TransferDirection, idx: usize) {
        let now = Instant::now();
        let starting_new = self.state != ActiveState::Active || self.active_dir != dir;
        if starting_new {
            self.state = ActiveState::Active;
            self.active_dir = dir;
            self.untracked_transferred = 0;
            self.error_msg.clear();
            self.speed_window_start = Some(now);
            self.speed_window_bytes = 0;
            self.last_speed_bps = 0;
        }
        self.active_index = idx;
        self.last_activity = Some(now);
    }

    fn handle_contents_response(
        &mut self,
        dir: TransferDirection,
        msg_flags: i32,
        stream_id: i32,
        requested_data: &[u8],
    ) -> Option<String> {
        let req = self.pending.remove(&stream_id)?;
        if req.direction != dir {
            return None;
        }
        let now = Instant::now();
        self.last_activity = Some(now);

        if msg_flags != CB_RESPONSE_OK {
            if self.state == ActiveState::Active && self.active_dir == dir {
                self.state = ActiveState::Error;
                self.error_msg = "Transferência interrompida pelo computador remoto".to_owned();
                self.last_speed_bps = 0;
                return Some(self.build_json());
            }
            return None;
        }

        let batch = match dir {
            TransferDirection::Send => &mut self.send_batch,
            TransferDirection::Recv => &mut self.recv_batch,
        };

        if req.dw_flags == FILECONTENTS_SIZE {
            if requested_data.len() >= 8 {
                if let Some(entry) = batch.files.get_mut(req.list_index) {
                    let size = u64::from_le_bytes([
                        requested_data[0],
                        requested_data[1],
                        requested_data[2],
                        requested_data[3],
                        requested_data[4],
                        requested_data[5],
                        requested_data[6],
                        requested_data[7],
                    ]);
                    entry.size = size;
                }
            }
            return None;
        }

        if req.dw_flags != FILECONTENTS_RANGE {
            return None;
        }

        let was_active = self.state == ActiveState::Active && self.active_dir == dir;
        if !was_active {
            self.state = ActiveState::Active;
            self.active_dir = dir;
            self.error_msg.clear();
            self.speed_window_start = Some(now);
            self.speed_window_bytes = 0;
            self.last_speed_bps = 0;
        }
        self.active_index = req.list_index;

        let chunk_len = requested_data.len() as u64;
        if let Some(slot) = batch.transferred.get_mut(req.list_index) {
            *slot = slot.saturating_add(chunk_len);
        } else {
            self.untracked_transferred = self.untracked_transferred.saturating_add(chunk_len);
        }

        self.record_speed_sample(chunk_len, now);

        let total_bytes = batch.total_bytes();
        let transferred_bytes = batch.total_transferred() + self.untracked_transferred;
        let has_more_pending = self.pending.values().any(|r| r.direction == dir);

        if total_bytes > 0 && transferred_bytes >= total_bytes && !has_more_pending {
            self.state = ActiveState::Done;
            self.last_speed_bps = 0;
            self.last_emit = Some(now);
            return Some(self.build_json());
        }

        if !was_active || self.should_emit() {
            self.last_emit = Some(now);
            return Some(self.build_json());
        }
        None
    }

    fn record_speed_sample(&mut self, bytes: u64, now: Instant) {
        self.speed_window_bytes = self.speed_window_bytes.saturating_add(bytes);
        let start = *self.speed_window_start.get_or_insert(now);
        let elapsed = now.duration_since(start);
        if elapsed >= Duration::from_secs(1) {
            let secs = elapsed.as_secs_f64();
            if secs > 0.0 {
                self.last_speed_bps = (self.speed_window_bytes as f64 / secs) as u64;
            }
            if elapsed >= Duration::from_secs(2) {
                self.speed_window_start = Some(now);
                self.speed_window_bytes = 0;
            }
        } else if self.last_speed_bps == 0 && elapsed.as_millis() >= 200 {
            self.last_speed_bps =
                ((self.speed_window_bytes as f64) / elapsed.as_secs_f64()) as u64;
        }
    }

    fn should_emit(&self) -> bool {
        match self.last_emit {
            None => true,
            Some(t) => t.elapsed() >= EMIT_INTERVAL,
        }
    }

    fn build_json(&self) -> String {
        let state_str = match self.state {
            ActiveState::Idle => "idle",
            ActiveState::Active => "active",
            ActiveState::Done => "done",
            ActiveState::Error => "error",
            ActiveState::Cancelled => "cancelled",
        };
        let batch = match self.active_dir {
            TransferDirection::Send => &self.send_batch,
            TransferDirection::Recv => &self.recv_batch,
        };
        let total_files = batch.non_dir_count().max(1);
        let file_index = (self.active_index + 1).min(total_files);
        let file_name = batch.file_name(self.active_index);
        let total_bytes = batch.total_bytes();
        let transferred_bytes = batch.total_transferred() + self.untracked_transferred;

        serde_json::json!({
            "state": state_str,
            "direction": self.active_dir.as_str(),
            "file_name": file_name,
            "file_index": file_index,
            "total_files": total_files,
            "transferred_bytes": transferred_bytes,
            "total_bytes": total_bytes,
            "speed_bps": self.last_speed_bps,
            "error": self.error_msg,
        })
        .to_string()
    }
}

fn find_fgd_format_id(format_list: &[(i32, String)]) -> Option<i32> {
    format_list
        .iter()
        .find(|(_, name)| name.eq_ignore_ascii_case("FileGroupDescriptorW"))
        .map(|(id, _)| *id)
}

pub fn parse_file_group_descriptor_w(data: &[u8]) -> Option<Vec<ClipFileEntry>> {
    if data.len() < 4 {
        return None;
    }
    let count = u32::from_le_bytes([data[0], data[1], data[2], data[3]]) as usize;
    if count == 0 || count > 16_384 {
        return None;
    }
    let needed = 4usize.checked_add(count.checked_mul(FILEDESCRIPTORW_SIZE)?)?;
    if data.len() < needed {
        return None;
    }

    let mut entries = Vec::with_capacity(count);
    for i in 0..count {
        let base = 4 + i * FILEDESCRIPTORW_SIZE;
        let dw_file_attributes =
            u32::from_le_bytes([data[base + 36], data[base + 37], data[base + 38], data[base + 39]]);
        let size_high =
            u32::from_le_bytes([data[base + 64], data[base + 65], data[base + 66], data[base + 67]])
                as u64;
        let size_low =
            u32::from_le_bytes([data[base + 68], data[base + 69], data[base + 70], data[base + 71]])
                as u64;
        let is_dir = (dw_file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
        let size = if is_dir {
            0
        } else {
            (size_high << 32) | size_low
        };

        let name_bytes = &data[base + 72..base + FILEDESCRIPTORW_SIZE];
        let mut utf16 = Vec::with_capacity(260);
        for chunk in name_bytes.chunks_exact(2) {
            let unit = u16::from_le_bytes([chunk[0], chunk[1]]);
            if unit == 0 {
                break;
            }
            utf16.push(unit);
        }
        let raw_name = String::from_utf16_lossy(&utf16);
        let display_name = raw_name
            .rsplit(['\\', '/'])
            .next()
            .unwrap_or(&raw_name)
            .to_owned();

        entries.push(ClipFileEntry {
            name: if display_name.is_empty() {
                format!("Arquivo {}", i + 1)
            } else {
                display_name
            },
            size,
            is_dir,
        });
    }
    Some(entries)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build_fgd(items: &[(&str, u64, bool)]) -> Vec<u8> {
        let mut buf = Vec::with_capacity(4 + items.len() * FILEDESCRIPTORW_SIZE);
        buf.extend_from_slice(&(items.len() as u32).to_le_bytes());
        for &(name, size, is_dir) in items {
            let mut desc = vec![0u8; FILEDESCRIPTORW_SIZE];
            let attrs = if is_dir { FILE_ATTRIBUTE_DIRECTORY } else { 0x20 };
            desc[36..40].copy_from_slice(&attrs.to_le_bytes());
            let high = (size >> 32) as u32;
            let low = (size & 0xFFFF_FFFF) as u32;
            desc[64..68].copy_from_slice(&high.to_le_bytes());
            desc[68..72].copy_from_slice(&low.to_le_bytes());
            for (idx, unit) in name.encode_utf16().take(259).enumerate() {
                let bytes = unit.to_le_bytes();
                desc[72 + idx * 2] = bytes[0];
                desc[72 + idx * 2 + 1] = bytes[1];
            }
            buf.extend_from_slice(&desc);
        }
        buf
    }

    #[test]
    fn parses_file_group_descriptor_w() {
        let data = build_fgd(&[("pasta", 0, true), ("pasta\\backup.bak", 5120, false)]);
        let parsed = parse_file_group_descriptor_w(&data).unwrap();
        assert_eq!(parsed.len(), 2);
        assert!(parsed[0].is_dir);
        assert_eq!(parsed[0].size, 0);
        assert!(!parsed[1].is_dir);
        assert_eq!(parsed[1].name, "backup.bak");
        assert_eq!(parsed[1].size, 5120);
    }

    #[test]
    fn tracks_send_progress_and_completion() {
        let mut tracker = ClipboardFileProgressTracker::default();
        tracker.on_outgoing(&ClipboardFile::FormatList {
            format_list: vec![(49300, "FileGroupDescriptorW".to_owned())],
        });
        tracker.on_incoming(&ClipboardFile::FormatDataRequest {
            requested_format_id: 49300,
        });
        let fgd = build_fgd(&[("doc.pdf", 10, false)]);
        tracker.on_outgoing(&ClipboardFile::FormatDataResponse {
            msg_flags: CB_RESPONSE_OK,
            format_data: fgd,
        });

        let (_, _, first_ui) = tracker.on_incoming(&ClipboardFile::FileContentsRequest {
            stream_id: 1,
            list_index: 0,
            dw_flags: FILECONTENTS_RANGE,
            n_position_low: 0,
            n_position_high: 0,
            cb_requested: 6,
            have_clip_data_id: false,
            clip_data_id: 0,
        });
        let first_val: serde_json::Value = serde_json::from_str(&first_ui.unwrap()).unwrap();
        assert_eq!(first_val["state"], "active");
        assert_eq!(first_val["direction"], "send");

        let partial = tracker.on_outgoing(&ClipboardFile::FileContentsResponse {
            msg_flags: CB_RESPONSE_OK,
            stream_id: 1,
            requested_data: vec![1, 2, 3, 4, 5, 6],
        });
        if let Some(p) = partial {
            let v: serde_json::Value = serde_json::from_str(&p).unwrap();
            assert_eq!(v["transferred_bytes"], 6);
        }

        tracker.on_incoming(&ClipboardFile::FileContentsRequest {
            stream_id: 2,
            list_index: 0,
            dw_flags: FILECONTENTS_RANGE,
            n_position_low: 6,
            n_position_high: 0,
            cb_requested: 4,
            have_clip_data_id: false,
            clip_data_id: 0,
        });
        let done_json = tracker
            .on_outgoing(&ClipboardFile::FileContentsResponse {
                msg_flags: CB_RESPONSE_OK,
                stream_id: 2,
                requested_data: vec![7, 8, 9, 10],
            })
            .unwrap();
        let done_val: serde_json::Value = serde_json::from_str(&done_json).unwrap();
        assert_eq!(done_val["state"], "done");
        assert_eq!(done_val["transferred_bytes"], 10);
        assert_eq!(done_val["total_bytes"], 10);
    }

    #[test]
    fn cancel_send_fails_pending_and_blocks_followup_requests() {
        let mut tracker = ClipboardFileProgressTracker::default();
        tracker.on_incoming(&ClipboardFile::FileContentsRequest {
            stream_id: 42,
            list_index: 0,
            dw_flags: FILECONTENTS_RANGE,
            n_position_low: 0,
            n_position_high: 0,
            cb_requested: 100,
            have_clip_data_id: false,
            clip_data_id: 0,
        });
        let (stop_local, replies, ui_json) = tracker.cancel();
        assert!(!stop_local);
        assert_eq!(replies.len(), 2);
        let ui: serde_json::Value = serde_json::from_str(&ui_json.unwrap()).unwrap();
        assert_eq!(ui["state"], "cancelled");

        let (suppress, fail_reply, _) = tracker.on_incoming(&ClipboardFile::FileContentsRequest {
            stream_id: 43,
            list_index: 0,
            dw_flags: FILECONTENTS_RANGE,
            n_position_low: 100,
            n_position_high: 0,
            cb_requested: 100,
            have_clip_data_id: false,
            clip_data_id: 0,
        });
        assert!(suppress);
        assert!(matches!(
            fail_reply,
            Some(ClipboardFile::FileContentsResponse {
                msg_flags: 2,
                stream_id: 43,
                ..
            })
        ));
    }
}
