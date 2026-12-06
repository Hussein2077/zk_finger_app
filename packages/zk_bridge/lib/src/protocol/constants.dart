/// Bumped only for changes that would break an older agent or client.
const int bridgeProtocolVersion = 1;

/// The agent listens on 127.0.0.1 only. The port can be changed in
/// `zk_agent.json`, but every web client must then be told about it.
const int defaultAgentPort = 8899;

/// How many presses of the same finger an enrollment merges into one template.
const int enrollPresses = 3;

/// The only message a client sends over the session socket.
const String cancelCommand = 'cancel';
