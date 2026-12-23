# Legacy module kept for Android.mk backward-compatibility testing.
# Slice evaluates this natively (tier 1); see docs/ARCHITECTURE.md.

LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := mintool
LOCAL_SRC_FILES := main.c
LOCAL_SHARED_LIBRARIES := libmini
LOCAL_CFLAGS := -Wall
include $(BUILD_EXECUTABLE)
