-- The one inference package this version works with. Another package changes only this record.
return {
    protocol = 1,
    capabilities = {'visible-v2', 'counts-v1', 'targets', 'immediate', 'rollout', 'cancel'},
    identity = {
        package = 'jimbomind-v2-pilot1',
        engine = 'f9b8ccaaaeabe2dda73fd357dc9047cb2e1b1dd95602ce9e7f50dff335e45158',
        sha256 = '8b8206f8f4bdb519d3b7ea89da57dcb5052801a17a9a26edb33d6b521e11c5f3',
        inputs = 2,
    },
    -- The difficulties it may be asked about, from White Stake up. It was trained on Gold Stake only.
    stakes = {'experimental', 'experimental', 'experimental', 'experimental', 'experimental', 'experimental', 'experimental', 'supported'},
    -- Whether players may have it think beyond the immediate advice.
    rollout = false,
}
