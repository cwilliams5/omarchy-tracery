.pragma library
// Shared by every copy of Tracery's QML in the shell (a .pragma library is
// one instance per engine): the service, for a bar widget hosted somewhere
// `shell.serviceFor` doesn't answer (another plugin's bar). Declared here,
// since a library refuses writes to names it doesn't declare.
var service = null
