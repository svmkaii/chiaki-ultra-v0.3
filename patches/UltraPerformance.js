.pragma library

// Keep the settings shared between the dashboard and the session menu.
var profiles = [
        {profile:0, algorithm:2, network:0, input:1, poll:0, sharp:30, target:0, budget:2},
        {profile:1, algorithm:6, network:3, input:0, poll:0, sharp:40, target:0, budget:4},
        {profile:2, algorithm:5, network:1, input:0, poll:0, sharp:45, target:0, budget:6},
        {profile:3},
        {profile:4, algorithm:6, network:3, input:1, poll:0, sharp:45, target:3, budget:3, key:0}
    ]

var names = ["Competitive", "Balanced", "Cinematic", "Custom", "RX 7900 XT — Ultra Low Latency 1440p"]

var frameModeNames = ["Standard", "Interpolation ×2", "Réactif ×2"]

function liveSettings(index) {
    var values = profiles[index]
    return {profile: 3, algorithm: values.algorithm, network: values.network,
            input: values.input, poll: values.poll, sharp: values.sharp, target: values.target,
            budget: values.budget, adaptive: 1, dering: 1, fallback: 1}
}

function snapshotLive(values) {
    var result = {}
    for (var key of Object.keys(liveSettings(0)))
        result[key] = values[key]
    return result
}
