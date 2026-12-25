load("//build_defs/rules/hb:app.bzl", _hb_app = "hb_app")
load("//build_defs/rules/hb:interface.bzl", _hb_interface = "hb_interface", _many = "many", _single = "single")
load("//build_defs/rules/hb:library.bzl", _hb_library = "hb_library")
load("//build_defs/rules/hb:module.bzl", _hb_fake = "hb_fake", _hb_feature = "hb_feature", _hb_service = "hb_service", _intent_handler = "intent_handler", _plugin = "plugin")

load("//build_defs/rules/hb:common.bzl", _SESSION_SOCKET = "SESSION_SOCKET")

SESSION_SOCKET = _SESSION_SOCKET
hb_app = _hb_app
hb_fake = _hb_fake
hb_feature = _hb_feature
hb_interface = _hb_interface
hb_library = _hb_library
hb_service = _hb_service
intent_handler = _intent_handler
many = _many
plugin = _plugin
single = _single
