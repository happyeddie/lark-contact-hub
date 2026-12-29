mod config;
mod feishu;
mod mcp;
mod pinyin;
mod service;
mod store;

use crate::config::default_data_dir;
use crate::service::HubService;
use std::sync::Arc;

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("warn")),
        )
        .with_writer(std::io::stderr)
        .init();

    if matches!(
        std::env::args().nth(1).as_deref(),
        Some("--help" | "-h" | "--version" | "-V")
    ) {
        eprintln!(
            "lark-contact-hub v{} — Codex 飞书通讯 Plugin (Stdio MCP Server)",
            env!("CARGO_PKG_VERSION")
        );
        return;
    }

    let service = HubService::new(default_data_dir());

    // Warm up & keep top recent conversations + latest message previews near-real-time (45s loop)
    {
        let svc = Arc::clone(&service);
        tokio::spawn(async move {
            svc.run_background_sync_loop().await;
        });
    }

    if let Err(e) = mcp::run_stdio_mcp(service).await {
        eprintln!("[lark-contact-hub] stdio MCP error: {e}");
        std::process::exit(1);
    }
}
