#pragma once
#include <flutter_plugin_registrar.h>

#ifdef AETHER_WINDOW_IMPL
#define AETHER_WINDOW_EXPORT __declspec(dllexport)
#else
#define AETHER_WINDOW_EXPORT __declspec(dllimport)
#endif

extern "C" AETHER_WINDOW_EXPORT void AetherWindowPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);
