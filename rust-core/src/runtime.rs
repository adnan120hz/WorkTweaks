//! Tokio runtime for blocking FFI entry points.
//!
//! Copied from the vendored idevice-ffi `lib.rs` @ aircard-ios
//! 1d8ba014 (`LOCAL_RUNTIME` + `run_sync_local`): a single global
//! multi-thread runtime. `run_sync_local` blocks the calling (FFI)
//! thread until the future completes; if called from inside a tokio
//! context it uses `block_in_place` instead of nesting `block_on`.

use std::sync::LazyLock;
use tokio::runtime::Runtime;

static LOCAL_RUNTIME: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .unwrap()
});

/// Spawn the future on the global runtime and block the current (FFI)
/// thread until the result. `F` need not be `Send` — the future runs
/// on the runtime via `block_on`, not via `spawn`.
pub fn run_sync_local<F, R>(fut: F) -> R
where
    F: std::future::Future<Output = R>,
    R: 'static,
{
    if tokio::runtime::Handle::try_current().is_ok() {
        tokio::task::block_in_place(|| LOCAL_RUNTIME.block_on(fut))
    } else {
        LOCAL_RUNTIME.block_on(fut)
    }
}
