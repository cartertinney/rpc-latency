//! Shared definitions for the `poke` RPC command used by the invoker and executor.

use azure_iot_operations_protocol::common::payload_serialize::{
    DeserializationError, FormatIndicator, PayloadSerialize, SerializedPayload,
};
use thiserror::Error;

/// Name of the RPC command (deliberately not "ping" to avoid confusion with MQTT PINGREQ).
pub const COMMAND_NAME: &str = "poke";
/// Topic pattern the executor listens on and the invoker sends requests to.
pub const REQUEST_TOPIC_PATTERN: &str = "rpc/poke/request";
/// Topic pattern the invoker receives responses on.
pub const RESPONSE_TOPIC_PATTERN: &str = "rpc/poke/response";

const CONTENT_TYPE: &str = "application/json";

#[derive(Clone, Debug, Default)]
pub struct PokeRequestPayload {}

#[derive(Clone, Debug, Default)]
pub struct PokeResponsePayload {}

#[derive(Debug, Error)]
pub enum PokeSerializerError {}

impl PayloadSerialize for PokeRequestPayload {
    type Error = PokeSerializerError;

    fn serialize(self) -> Result<SerializedPayload, PokeSerializerError> {
        Ok(SerializedPayload {
            payload: Vec::new(),
            content_type: CONTENT_TYPE.to_string(),
            format_indicator: FormatIndicator::Utf8EncodedCharacterData,
        })
    }

    fn deserialize(
        _payload: &[u8],
        _content_type: Option<&String>,
        _format_indicator: &FormatIndicator,
    ) -> Result<PokeRequestPayload, DeserializationError<PokeSerializerError>> {
        Ok(PokeRequestPayload {})
    }
}

impl PayloadSerialize for PokeResponsePayload {
    type Error = PokeSerializerError;

    fn serialize(self) -> Result<SerializedPayload, PokeSerializerError> {
        Ok(SerializedPayload {
            payload: Vec::new(),
            content_type: CONTENT_TYPE.to_string(),
            format_indicator: FormatIndicator::Utf8EncodedCharacterData,
        })
    }

    fn deserialize(
        _payload: &[u8],
        _content_type: Option<&String>,
        _format_indicator: &FormatIndicator,
    ) -> Result<PokeResponsePayload, DeserializationError<PokeSerializerError>> {
        Ok(PokeResponsePayload {})
    }
}
