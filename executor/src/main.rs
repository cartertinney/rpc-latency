use std::time::Duration;

use env_logger::Builder;

use azure_iot_operations_mqtt::aio::connection_settings::MqttConnectionSettingsBuilder;
use azure_iot_operations_mqtt::session::{Session, SessionOptionsBuilder};
use azure_iot_operations_protocol::application::ApplicationContextBuilder;
use azure_iot_operations_protocol::rpc_command;
use common::{PokeRequestPayload, PokeResponsePayload, COMMAND_NAME, REQUEST_TOPIC_PATTERN};

const CLIENT_ID: &str = "executor";
const HOSTNAME: &str = "localhost";
const PORT: u16 = 1883;

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    Builder::new()
        .filter_level(log::LevelFilter::Info)
        .format_timestamp(None)
        .init();

    // Connect to the AIO MQ broker deployed by deploy-mq.sh (port 1883, no auth, no TLS).
    let connection_settings = MqttConnectionSettingsBuilder::default()
        .client_id(CLIENT_ID)
        .hostname(HOSTNAME)
        .tcp_port(PORT)
        .keep_alive(Duration::from_secs(5))
        .use_tls(false)
        .build()?;
    let session_options = SessionOptionsBuilder::default()
        .connection_settings(connection_settings)
        .build()?;
    let session = Session::new(session_options)?;

    let application_context = ApplicationContextBuilder::default().build()?;

    // RPC command executor for the 'poke' command.
    let executor_options = rpc_command::executor::OptionsBuilder::default()
        .request_topic_pattern(REQUEST_TOPIC_PATTERN)
        .command_name(COMMAND_NAME)
        .build()?;
    let executor: rpc_command::Executor<PokeRequestPayload, PokeResponsePayload> =
        rpc_command::Executor::new(
            application_context,
            session.create_managed_client(),
            executor_options,
        )?;

    // Run the session and the executor loop concurrently.
    tokio::select! {
        r = executor_loop(executor) => r.map_err(|e| e as Box<dyn std::error::Error>)?,
        sr = session.run() => sr?,
    }
    Ok(())
}

/// Handle incoming 'poke' command requests: log each one, then respond.
async fn executor_loop(
    mut executor: rpc_command::Executor<PokeRequestPayload, PokeResponsePayload>,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    while let Some(recv_result) = executor.recv().await {
        let request = recv_result?;

        // Simulate the executor doing some work before responding.
        // NOTE: synchronous logging is not constant-time — stderr/terminal writes can
        // intermittently block for milliseconds, which shows up as jitter in the
        // invoker's measured round-trip. Swap for a fixed sleep if a deterministic
        // pre-response cost is needed.
        log::info!("Received '{COMMAND_NAME}' command request");

        let response = rpc_command::executor::ResponseBuilder::default()
            .payload(PokeResponsePayload::default())
            .unwrap()
            .build()
            .unwrap();
        match request.complete(response).await {
            Ok(()) => log::info!("Sent response to '{COMMAND_NAME}' command request"),
            Err(e) => log::error!("Error sending response: {e}"),
        }
    }

    executor.shutdown().await?;
    Ok(())
}
