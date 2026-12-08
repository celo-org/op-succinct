use std::{fmt::Debug, sync::Arc};

use anyhow::{anyhow, Result};
use async_trait::async_trait;
use celo_derive::CeloEthereumDataSource;
use celo_genesis::CeloRollupConfig;
use celo_proof::{
    new_celo_oracle_pipeline, CeloDerivationPipeline, CeloOracleL2ChainProvider, CeloOraclePipeline,
};
use kona_derive::BlobProvider;
use kona_driver::PipelineCursor;
use kona_genesis::L1ChainConfig;
use kona_preimage::CommsClient;
use kona_proof::{l1::OracleL1ChainProvider, FlushableCache};
use op_succinct_client_utils::witness::executor::WitnessExecutor;
use spin::RwLock;

pub struct ETHDAWitnessExecutor<O, B>
where
    O: CommsClient + FlushableCache + Send + Sync + Debug,
    B: BlobProvider + Send + Sync + Debug + Clone,
{
    _marker: std::marker::PhantomData<(O, B)>,
}

#[allow(clippy::new_without_default)]
impl<O, B> ETHDAWitnessExecutor<O, B>
where
    O: CommsClient + FlushableCache + Send + Sync + Debug,
    B: BlobProvider + Send + Sync + Debug + Clone,
{
    pub fn new() -> Self {
        Self { _marker: std::marker::PhantomData }
    }
}

#[async_trait]
impl<O, B> WitnessExecutor for ETHDAWitnessExecutor<O, B>
where
    O: CommsClient + FlushableCache + Send + Sync + Debug + 'static,
    B: BlobProvider + Send + Sync + Debug + Clone,
{
    type O = O;
    type B = B;
    type L1 = OracleL1ChainProvider<Self::O>;
    type L2 = CeloOracleL2ChainProvider<Self::O>;
    type DA = CeloEthereumDataSource<Self::L1, Self::B>;

    async fn create_pipeline(
        &self,
        rollup_config: Arc<CeloRollupConfig>,
        l1_config: Arc<L1ChainConfig>,
        cursor: Arc<RwLock<PipelineCursor>>,
        oracle: Arc<Self::O>,
        beacon: Self::B,
        l1_provider: Self::L1,
        l2_provider: Self::L2,
    ) -> Result<CeloOraclePipeline<Self::O, CeloDerivationPipeline<Self::DA, Self::L1, Self::L2>>>
    {
        let da_provider =
            CeloEthereumDataSource::new_from_parts(l1_provider.clone(), beacon, &rollup_config)
                .map_err(|e| anyhow!("failed to build Celo Ethereum data source: {e}"))?;
        Ok(new_celo_oracle_pipeline(
            Arc::new(rollup_config.op_rollup_config.clone()),
            l1_config,
            cursor,
            oracle,
            da_provider,
            l1_provider,
            l2_provider,
            // No interop dependency set: OP Succinct chains are non-interop.
            None,
        )
        .await?)
    }
}
