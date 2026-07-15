use std::time::{Duration, Instant};

use env_logger::Builder;

use azure_iot_operations_mqtt::aio::connection_settings::MqttConnectionSettingsBuilder;
use azure_iot_operations_mqtt::session::{Session, SessionOptionsBuilder};
use azure_iot_operations_protocol::application::ApplicationContextBuilder;
use azure_iot_operations_protocol::rpc_command;
use common::{
    PokeRequestPayload, PokeResponsePayload, COMMAND_NAME, REQUEST_TOPIC_PATTERN,
    RESPONSE_TOPIC_PATTERN,
};

const CLIENT_ID: &str = "invoker";
const HOSTNAME: &str = "localhost";
const PORT: u16 = 1883;

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    Builder::new()
        .filter_level(log::LevelFilter::Info)
        .format_timestamp(None)
        .init();

    // Optional positional arg: number of pokes to send (default: run indefinitely).
    let count: Option<u64> = match std::env::args().nth(1) {
        Some(arg) => Some(
            arg.parse()
                .map_err(|_| format!("invalid poke count '{arg}': expected a positive integer"))?,
        ),
        None => None,
    };
    match count {
        Some(n) => log::info!("Will send {n} poke(s), then exit."),
        None => log::info!("Sending pokes indefinitely (Ctrl-C to stop)."),
    }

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

    // RPC command invoker for the 'poke' command.
    let invoker_options = rpc_command::invoker::OptionsBuilder::default()
        .request_topic_pattern(REQUEST_TOPIC_PATTERN)
        .response_topic_pattern(RESPONSE_TOPIC_PATTERN.to_string())
        .command_name(COMMAND_NAME)
        .build()?;
    let invoker: rpc_command::Invoker<PokeRequestPayload, PokeResponsePayload> =
        rpc_command::Invoker::new(
            application_context,
            session.create_managed_client(),
            invoker_options,
        )?;

    // Run the session and the invoke loop concurrently.
    tokio::select! {
        () = invoke_loop(invoker, count) => (),
        sr = session.run() => sr?,
    }
    Ok(())
}

/// Invoke the 'poke' command on the executor back-to-back (no inter-poke delay).
/// When `count` is `Some(n)`, stop after `n` measured pokes; when `None`, run
/// indefinitely.
async fn invoke_loop(
    invoker: rpc_command::Invoker<PokeRequestPayload, PokeResponsePayload>,
    count: Option<u64>,
) {
    // Warm-up invoke: the first invoke lazily subscribes to the response topic (an extra
    // SUBSCRIBE/SUBACK round-trip), so it is not representative of steady-state latency.
    // Run one throwaway invoke to establish the subscription before timing begins.
    log::info!("Warming up (establishing response subscription)...");
    let warmup = rpc_command::invoker::RequestBuilder::default()
        .payload(PokeRequestPayload::default())
        .unwrap()
        .timeout(Duration::from_secs(10))
        .build()
        .unwrap();
    let warmup_sent_at = Instant::now();
    match invoker.invoke(warmup).await {
        Ok(_) => {
            let round_trip = Instant::now().duration_since(warmup_sent_at);
            log::info!(
                "Warm-up round-trip time: {:.3} ms",
                round_trip.as_secs_f64() * 1000.0
            );
        }
        Err(e) => log::error!("Warm-up invoke failed: {e}"),
    }

    let mut samples: Vec<f64> = Vec::new();
    let mut sent: u64 = 0;
    loop {
        // One poke, interruptible by Ctrl-C so we can still report stats on exit.
        tokio::select! {
            biased;
            _ = tokio::signal::ctrl_c() => {
                log::info!("Interrupted.");
                break;
            }
            maybe_rtt = invoke_once(&invoker) => {
                if let Some(rtt_ms) = maybe_rtt {
                    log::info!("Round-trip time: {rtt_ms:.3} ms");
                    samples.push(rtt_ms);
                }
            }
        }

        sent += 1;
        if let Some(max) = count {
            if sent >= max {
                log::info!("Completed {sent} poke(s).");
                break;
            }
        }
    }

    report_stats(&samples);
}

/// Perform a single 'poke' invocation, returning its round-trip time in
/// milliseconds on success, or `None` if the invocation errored.
async fn invoke_once(
    invoker: &rpc_command::Invoker<PokeRequestPayload, PokeResponsePayload>,
) -> Option<f64> {
    let request = rpc_command::invoker::RequestBuilder::default()
        .payload(PokeRequestPayload::default())
        .unwrap()
        .timeout(Duration::from_secs(10))
        .build()
        .unwrap();
    log::info!("Invoking '{COMMAND_NAME}' command...");
    let sent_at = Instant::now();
    match invoker.invoke(request).await {
        Ok(_) => Some(Instant::now().duration_since(sent_at).as_secs_f64() * 1000.0),
        Err(e) => {
            log::error!("Error invoking '{COMMAND_NAME}': {e}");
            None
        }
    }
}

/// Log mean, median, variance, standard deviation, and p99 of the collected
/// round-trip samples (in milliseconds).
fn report_stats(samples: &[f64]) {
    if samples.is_empty() {
        log::info!("No round-trip samples collected.");
        return;
    }
    let n = samples.len();
    let mean = samples.iter().sum::<f64>() / n as f64;

    let mut sorted = samples.to_vec();
    sorted.sort_by(|a, b| a.partial_cmp(b).expect("round-trip times are finite"));
    let median = if n % 2 == 1 {
        sorted[n / 2]
    } else {
        (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    };

    // p99 via nearest-rank on the sorted samples.
    let p99_idx = (((99.0 / 100.0) * n as f64).ceil() as usize)
        .saturating_sub(1)
        .min(n - 1);
    let p99 = sorted[p99_idx];

    // Sample variance (Bessel's correction, n-1); undefined for a single sample.
    let variance = if n > 1 {
        samples.iter().map(|x| (x - mean).powi(2)).sum::<f64>() / (n - 1) as f64
    } else {
        0.0
    };
    let std_dev = variance.sqrt();

    log::info!("--- Round-trip stats over {n} poke(s) ---");
    log::info!("Mean:     {mean:.3} ms");
    log::info!("Median:   {median:.3} ms");
    log::info!("p99:      {p99:.3} ms");
    log::info!("Variance: {variance:.3} ms^2");
    log::info!("Std dev:  {std_dev:.3} ms");
}
