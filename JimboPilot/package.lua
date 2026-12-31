-- The one inference package this version works with. Another package changes only this record.
return {
    protocol = 1,
    capabilities = {'visible-v2', 'counts-v1', 'targets', 'immediate', 'rollout', 'cancel'},
    identity = {
        package = 'p4a8-dev1-counts',
        engine = 'b2b204a99d08859f0f4007921a25724459817eed6e960dc69bdbae71ceb643b0',
        sha256 = '8b8206f8f4bdb519d3b7ea89da57dcb5052801a17a9a26edb33d6b521e11c5f3',
        inputs = 2,
    },
    stakes = {[8] = true},
    -- Whether players may have it think beyond the immediate advice.
    rollout = false,
}
