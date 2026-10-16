//! C ABI over the client half of SPAKE2 (`spake2` crate, `Ed25519Group`), so
//! the Flutter app derives exactly the key the Rust hub derives.
//!
//! The hub runs `start_b(password, id_a = pairing_id, id_b = "qcopy-hub")`
//! (QCopy/hub/crates/service/src/pairing.rs). Callers pass the same password
//! bytes and the same two identities in the same order — the identities are
//! bound into the transcript, so a mismatch yields a different key rather than
//! an error, which is why the pairing layer treats it as a silent failure.
//!
//! Memory contract: `qcopy_spake2_start` publishes an opaque session handle;
//! `qcopy_spake2_finish` consumes it on **every** outcome (success or error),
//! and `qcopy_spake2_abort` releases a session that is abandoned early.

use std::os::raw::c_void;
use spake2::{Ed25519Group, Identity, Password, Spake2};

/// Call succeeded.
pub const QCOPY_OK: i32 = 0;
/// A pointer was null, or a length was implausible.
pub const QCOPY_ERR_INVALID_INPUT: i32 = 1;
/// Output buffer too small for the message / key.
pub const QCOPY_ERR_BUFFER_TOO_SMALL: i32 = 2;
/// The peer message is not a valid SPAKE2 wire message for this group.
pub const QCOPY_ERR_PEER_MESSAGE: i32 = 3;
/// The underlying crate produced something of an unexpected shape.
pub const QCOPY_ERR_UNEXPECTED: i32 = 4;

/// SPAKE2 wire message length: one side byte + a 32-byte group element.
pub const QCOPY_MSG_LEN: usize = 33;
/// Shared secret length for `Ed25519Group`.
pub const QCOPY_KEY_LEN: usize = 32;

/// Refuse lengths beyond this: a bogus `len` from the caller must not turn into
/// an out-of-bounds read.
const MAX_INPUT_LEN: usize = 1024 * 1024;

struct Session {
    state: Spake2<Ed25519Group>,
}

/// SPAKE2 wire message length the caller must provide room for.
#[no_mangle]
pub extern "C" fn qcopy_spake2_msg_len() -> usize {
    QCOPY_MSG_LEN
}

/// Shared-secret length the caller must provide room for.
#[no_mangle]
pub extern "C" fn qcopy_spake2_key_len() -> usize {
    QCOPY_KEY_LEN
}

/// Starts the client ("A") half and writes this side's message.
///
/// # Safety
/// `password` / `id_a` / `id_b` must point to `len` readable bytes; `out_msg`
/// must have room for `qcopy_spake2_msg_len()` bytes; `*out_session` receives an
/// opaque handle owned by the caller until finish/abort.
#[no_mangle]
pub unsafe extern "C" fn qcopy_spake2_start(
    password: *const u8,
    password_len: usize,
    id_a: *const u8,
    id_a_len: usize,
    id_b: *const u8,
    id_b_len: usize,
    out_msg: *mut u8,
    out_msg_len: usize,
    out_session: *mut *mut c_void,
) -> i32 {
    let (Some(pw), Some(ia), Some(ib)) = (
        as_bytes(password, password_len),
        as_bytes(id_a, id_a_len),
        as_bytes(id_b, id_b_len),
    ) else {
        return QCOPY_ERR_INVALID_INPUT;
    };
    if out_msg.is_null() || out_session.is_null() {
        return QCOPY_ERR_INVALID_INPUT;
    }
    if out_msg_len < QCOPY_MSG_LEN {
        return QCOPY_ERR_BUFFER_TOO_SMALL;
    }

    let (state, msg) = Spake2::<Ed25519Group>::start_a(
        &Password::new(pw),
        &Identity::new(ia),
        &Identity::new(ib),
    );
    if msg.len() != QCOPY_MSG_LEN {
        return QCOPY_ERR_UNEXPECTED;
    }
    std::ptr::copy_nonoverlapping(msg.as_ptr(), out_msg, QCOPY_MSG_LEN);
    *out_session = Box::into_raw(Box::new(Session { state })) as *mut c_void;
    QCOPY_OK
}

/// Completes the exchange and writes the shared secret. Consumes `session`.
///
/// # Safety
/// `session` must be a live handle from `qcopy_spake2_start` (used at most
/// once); `peer_msg` must point to `peer_msg_len` readable bytes; `out_key` must
/// have room for `qcopy_spake2_key_len()` bytes.
#[no_mangle]
pub unsafe extern "C" fn qcopy_spake2_finish(
    session: *mut c_void,
    peer_msg: *const u8,
    peer_msg_len: usize,
    out_key: *mut u8,
    out_key_len: usize,
) -> i32 {
    if session.is_null() {
        return QCOPY_ERR_INVALID_INPUT;
    }
    // Reclaimed before any early return: the handle never survives this call.
    let state = Box::from_raw(session as *mut Session).state;

    let Some(peer) = as_bytes(peer_msg, peer_msg_len) else {
        return QCOPY_ERR_INVALID_INPUT;
    };
    if out_key.is_null() {
        return QCOPY_ERR_INVALID_INPUT;
    }
    if out_key_len < QCOPY_KEY_LEN {
        return QCOPY_ERR_BUFFER_TOO_SMALL;
    }

    match state.finish(peer) {
        Ok(key) if key.len() == QCOPY_KEY_LEN => {
            std::ptr::copy_nonoverlapping(key.as_ptr(), out_key, QCOPY_KEY_LEN);
            QCOPY_OK
        }
        Ok(_) => QCOPY_ERR_UNEXPECTED,
        Err(_) => QCOPY_ERR_PEER_MESSAGE,
    }
}

/// Releases a session that never reached `qcopy_spake2_finish`. Null is fine.
///
/// # Safety
/// `session` must be a live, unconsumed handle from `qcopy_spake2_start`.
#[no_mangle]
pub unsafe extern "C" fn qcopy_spake2_abort(session: *mut c_void) {
    if !session.is_null() {
        drop(Box::from_raw(session as *mut Session));
    }
}

unsafe fn as_bytes<'a>(ptr: *const u8, len: usize) -> Option<&'a [u8]> {
    if ptr.is_null() || len > MAX_INPUT_LEN {
        return None;
    }
    if len == 0 {
        return Some(&[]);
    }
    Some(std::slice::from_raw_parts(ptr, len))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ptr;

    /// Runs one full client(here) ↔ hub(crate) exchange and returns both keys.
    fn exchange(pw: &[u8], id_a: &[u8], id_b: &[u8]) -> (Vec<u8>, Vec<u8>) {
        let mut msg_a = [0u8; QCOPY_MSG_LEN];
        let mut handle: *mut c_void = ptr::null_mut();
        let rc = unsafe {
            qcopy_spake2_start(
                pw.as_ptr(),
                pw.len(),
                id_a.as_ptr(),
                id_a.len(),
                id_b.as_ptr(),
                id_b.len(),
                msg_a.as_mut_ptr(),
                msg_a.len(),
                &mut handle,
            )
        };
        assert_eq!(rc, QCOPY_OK, "start failed");

        // Hub side, mirroring spake2_start_server(): start_b(pw, id_a, id_b).
        let (hub_state, msg_b) = Spake2::<Ed25519Group>::start_b(
            &Password::new(pw),
            &Identity::new(id_a),
            &Identity::new(id_b),
        );
        assert_eq!(msg_b.len(), QCOPY_MSG_LEN);
        let hub_key = hub_state.finish(&msg_a).expect("hub finish");

        let mut client_key = [0u8; QCOPY_KEY_LEN];
        let rc = unsafe {
            qcopy_spake2_finish(
                handle,
                msg_b.as_ptr(),
                msg_b.len(),
                client_key.as_mut_ptr(),
                client_key.len(),
            )
        };
        assert_eq!(rc, QCOPY_OK, "finish failed");
        (hub_key, client_key.to_vec())
    }

    #[test]
    fn client_and_hub_derive_the_same_key() {
        let pw = [0x42u8; 32];
        let (hub, client) = exchange(&pw, b"30A2D951", b"qcopy-hub");
        assert_eq!(hub.as_slice(), client.as_slice());
    }

    #[test]
    fn identities_are_bound_into_the_transcript() {
        // Same password, different pairing id: keys must diverge, which is what
        // makes a wrong id a silent mismatch rather than an error.
        let pw = [0x42u8; 32];
        let (_, key_a) = exchange(&pw, b"30A2D951", b"qcopy-hub");
        let (_, key_b) = exchange(&pw, b"OTHER-ID", b"qcopy-hub");
        assert_ne!(key_a, key_b);
    }

    #[test]
    fn a_tampered_peer_message_is_rejected() {
        let pw = [0x42u8; 32];
        let mut msg_a = [0u8; QCOPY_MSG_LEN];
        let mut handle: *mut c_void = ptr::null_mut();
        unsafe {
            assert_eq!(
                qcopy_spake2_start(
                    pw.as_ptr(),
                    pw.len(),
                    b"A".as_ptr(),
                    1,
                    b"B".as_ptr(),
                    1,
                    msg_a.as_mut_ptr(),
                    msg_a.len(),
                    &mut handle,
                ),
                QCOPY_OK
            );
            let mut key = [0u8; QCOPY_KEY_LEN];
            // Shorter than one message: the crate must refuse it.
            assert_eq!(
                qcopy_spake2_finish(handle, msg_a.as_ptr(), 4, key.as_mut_ptr(), key.len()),
                QCOPY_ERR_PEER_MESSAGE
            );
        }
    }

    #[test]
    fn abort_releases_an_abandoned_session() {
        let pw = [0x42u8; 32];
        let mut msg_a = [0u8; QCOPY_MSG_LEN];
        let mut handle: *mut c_void = ptr::null_mut();
        unsafe {
            assert_eq!(
                qcopy_spake2_start(
                    pw.as_ptr(),
                    pw.len(),
                    b"A".as_ptr(),
                    1,
                    b"B".as_ptr(),
                    1,
                    msg_a.as_mut_ptr(),
                    msg_a.len(),
                    &mut handle,
                ),
                QCOPY_OK
            );
            qcopy_spake2_abort(handle);
            qcopy_spake2_abort(ptr::null_mut());
        }
    }

    #[test]
    fn null_and_oversized_inputs_are_refused() {
        let pw = [0x42u8; 32];
        let mut msg_a = [0u8; QCOPY_MSG_LEN];
        let mut handle: *mut c_void = ptr::null_mut();
        unsafe {
            assert_eq!(
                qcopy_spake2_start(
                    ptr::null(),
                    0,
                    b"A".as_ptr(),
                    1,
                    b"B".as_ptr(),
                    1,
                    msg_a.as_mut_ptr(),
                    msg_a.len(),
                    &mut handle,
                ),
                QCOPY_ERR_INVALID_INPUT
            );
            assert_eq!(
                qcopy_spake2_start(
                    pw.as_ptr(),
                    MAX_INPUT_LEN + 1,
                    b"A".as_ptr(),
                    1,
                    b"B".as_ptr(),
                    1,
                    msg_a.as_mut_ptr(),
                    msg_a.len(),
                    &mut handle,
                ),
                QCOPY_ERR_INVALID_INPUT
            );
            assert_eq!(
                qcopy_spake2_finish(ptr::null_mut(), msg_a.as_ptr(), msg_a.len(), msg_a.as_mut_ptr(), msg_a.len()),
                QCOPY_ERR_INVALID_INPUT
            );
        }
    }
}
