#ifndef BRODER_EXTENSIONS_RUNTIME_H
#define BRODER_EXTENSIONS_RUNTIME_H
#include <stdbool.h>
// Main-thread only. Objects use Objective-C ABI but remain opaque to Zig.
// create and toolbar return retained objects. destroy tears down AND releases
// the manager. Controller is borrowed. Root retains reply tokens until callback.
typedef void (*BroderExtensionsChanged)(void);
typedef void *(*BroderExtensionsNavigate)(int operation, void *nativeWindow, void *tabIdentifier, void *URL);
typedef void (*BroderExtensionsReply)(void *token, void *result, void *errorCode, void *errorMessage);
// navigate: 0 load, 1 new tab, 2 activate, 3 close, 4 new regular window,
// 5 open broder://extensions, 6 new background tab, 7 new pop-up window over
// the given one. Root synchronously syncs after browser mutations.
void *broder_extensions_create(void *profileDirectoryURL, void *websiteDataStore, BroderExtensionsChanged, BroderExtensionsNavigate);
void broder_extensions_destroy(void *manager);
void *broder_extensions_controller(void *manager);
void broder_extensions_sync(void *manager, void *windows);
void *broder_extensions_toolbar(void *manager, void *nativeWindow);
double broder_extensions_toolbar_width(void *manager, void *nativeWindow);
// Call only for a subframe navigation; never authorize an extension main-frame URL.
bool broder_extensions_allows_subframe(void *manager, void *webView, void *URL);
// Call for a main-frame website navigation. True means an extension's sign-in
// pop-up has reached its redirect address: cancel the load, Broder closes it.
bool broder_extensions_claims_navigation(void *manager, void *webView, void *URL);
// Sidebar view is borrowed; add/remove it during native window layout. Width is zero when closed.
void *broder_extensions_sidebar(void *manager, void *nativeWindow);
double broder_extensions_sidebar_width(void *manager, void *nativeWindow);
// Returns a retained NSMenu populated on demand for a live regular tab, or NULL.
void *broder_extensions_tab_menu(void *manager, void *tabIdentifier);
// extensions.get/install/cancel/setEnabled/remove/options/revealLog only. Prepare is
// exclusively initiated by native toolbar from the actual selected CWS URL.
void broder_extensions_request(void *manager, void *method, void *params, void *token, BroderExtensionsReply);
#endif
