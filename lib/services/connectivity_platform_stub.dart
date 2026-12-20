/// Non-web builds report online; a failed request surfaces its own error.
bool browserOnline() => true;
void listenBrowserConnectivity(void Function(bool online) onChange) {}
