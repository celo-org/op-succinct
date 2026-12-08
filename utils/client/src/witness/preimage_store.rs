use alloy_primitives::keccak256;
use async_trait::async_trait;
use kona_preimage::{
    errors::{PreimageOracleError, PreimageOracleResult},
    HintWriterClient, PreimageKey, PreimageKeyType, PreimageOracleClient,
};
use kona_proof::FlushableCache;
use serde::{Deserialize, Serialize};
use sha2::Digest;
use std::collections::{hash_map::Entry, HashMap};

#[derive(
    Clone, Debug, Default, Serialize, Deserialize, rkyv::Serialize, rkyv::Archive, rkyv::Deserialize,
)]
pub struct PreimageStore {
    pub preimage_map: HashMap<PreimageKey, Vec<u8>>,
}

impl PreimageStore {
    pub fn check_preimages(&self) -> PreimageOracleResult<()> {
        for (key, value) in &self.preimage_map {
            check_preimage(key, value)?;
        }
        Ok(())
    }

    pub fn save_preimage(&mut self, key: PreimageKey, value: Vec<u8>) -> PreimageOracleResult<()> {
        check_preimage(&key, &value)?;

        match self.preimage_map.entry(key) {
            Entry::Vacant(e) => {
                e.insert(value);
            }
            Entry::Occupied(e) => {
                if e.get() != &value {
                    return Err(PreimageOracleError::Other("cannot overwrite key".to_string()))
                }
            }
        };

        Ok(())
    }
}

/// Check that the preimage matches the expected hash.
pub fn check_preimage(key: &PreimageKey, value: &[u8]) -> PreimageOracleResult<()> {
    if let Some(expected_hash) = match key.key_type() {
        PreimageKeyType::Keccak256 => Some(keccak256(value).0),
        PreimageKeyType::Sha256 => Some(sha2::Sha256::digest(value).into()),
        PreimageKeyType::Local | PreimageKeyType::GlobalGeneric => None,
        PreimageKeyType::Precompile => unimplemented!("Precompile not supported in zkVM"),
        PreimageKeyType::Blob => unreachable!("Blob keys validated in blob witness"),
    } {
        if key != &PreimageKey::new(expected_hash, key.key_type()) {
            return Err(PreimageOracleError::InvalidPreimageKey);
        }
    }
    Ok(())
}

#[async_trait]
impl HintWriterClient for PreimageStore {
    async fn write(&self, _hint: &str) -> PreimageOracleResult<()> {
        Ok(())
    }
}

#[async_trait]
impl PreimageOracleClient for PreimageStore {
    async fn get(&self, key: PreimageKey) -> PreimageOracleResult<Vec<u8>> {
        let Some(value) = self.preimage_map.get(&key) else {
            return Err(PreimageOracleError::InvalidPreimageKey);
        };
        Ok(value.clone())
    }

    async fn get_exact(&self, key: PreimageKey, buf: &mut [u8]) -> PreimageOracleResult<()> {
        buf.copy_from_slice(&self.get(key).await?);
        Ok(())
    }
}

impl FlushableCache for PreimageStore {
    fn flush(&self) {}
}

/// A [`PreimageStore`] read by the range program: a key missing from the witness panics.
///
/// Kona treats some oracle errors as protocol outcomes rather than failures: span batch validation
/// skips a batch whose parent or overlapped blocks cannot be read. The prover chooses which
/// preimages the witness contains, so an error would let it choose that outcome. Panicking makes a
/// witness with a missing preimage unprovable instead.
///
/// Same as `WitnessOracle` in Kona's SP1 client (ethereum-optimism/optimism#23235).
#[derive(Clone, Debug)]
pub struct WitnessOracle(PreimageStore);

impl WitnessOracle {
    /// Crate-private so that only
    /// [`WitnessData::get_oracle_and_blob_provider`](super::WitnessData::get_oracle_and_blob_provider),
    /// which first checks the preimages, can construct one.
    pub(crate) const fn new(store: PreimageStore) -> Self {
        Self(store)
    }
}

#[async_trait]
impl HintWriterClient for WitnessOracle {
    async fn write(&self, _hint: &str) -> PreimageOracleResult<()> {
        Ok(())
    }
}

#[async_trait]
impl PreimageOracleClient for WitnessOracle {
    async fn get(&self, key: PreimageKey) -> PreimageOracleResult<Vec<u8>> {
        let Some(value) = self.0.preimage_map.get(&key) else {
            panic!("requested preimage key not present in witness: {key}");
        };
        Ok(value.clone())
    }

    async fn get_exact(&self, key: PreimageKey, buf: &mut [u8]) -> PreimageOracleResult<()> {
        buf.copy_from_slice(&self.get(key).await?);
        Ok(())
    }
}

impl FlushableCache for WitnessOracle {
    fn flush(&self) {}
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::witness::{BlobData, DefaultWitnessData, WitnessData};

    async fn read_from_witness(stored: &[u8], requested: &[u8]) -> Vec<u8> {
        let key = |value: &[u8]| PreimageKey::new_keccak256(*keccak256(value));
        let mut store = PreimageStore::default();
        store.save_preimage(key(stored), stored.to_vec()).unwrap();
        let witness = DefaultWitnessData::from_parts(store, BlobData::default());
        let (oracle, _) = witness.get_oracle_and_blob_provider().await.unwrap();
        oracle.get(key(requested)).await.unwrap_or_default()
    }

    #[tokio::test]
    async fn witness_oracle_returns_present_preimage() {
        assert_eq!(read_from_witness(b"a", b"a").await, b"a");
    }

    #[tokio::test]
    #[should_panic(expected = "requested preimage key not present in witness")]
    async fn witness_oracle_panics_on_missing_preimage() {
        read_from_witness(b"a", b"b").await;
    }
}
