.pragma library
// Shared by every copy of Tracery's QML in the shell (a .pragma library is
// one instance per engine): the service, for a bar widget hosted somewhere
// `shell.serviceFor` doesn't answer (another plugin's bar). Declared here,
// since a library refuses writes to names it doesn't declare.
var service = null
// What Tracery has said once (notifyOnce's keys, and the settings file's
// problem): here, not in the service, so a plugin reload (Omarchy remakes
// every plugin's service when any plugin folder changes) doesn't say it
// again. Once per shell.
var notified = Object.create(null)
var notifiedProblem = ""
// Changes a copy of the service hadn't saved yet when it went (saves are
// batched), for the copy that takes over: { file, at, changes }.
var unsaved = null
