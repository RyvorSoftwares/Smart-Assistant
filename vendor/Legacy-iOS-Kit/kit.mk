# Include after common.mk and before application.mk.
# Set LIK_ROOT and LIK_MODULES before including this file.
LIK_ROOT ?= vendor/Legacy-iOS-Kit
LIK_MODULES ?= Core
LIK_VALID_MODULES := Core Network Secrets UI Discovery
ifneq ($(filter-out $(LIK_VALID_MODULES),$(LIK_MODULES)),)
$(error Unknown Legacy iOS Kit module: $(filter-out $(LIK_VALID_MODULES),$(LIK_MODULES)))
endif
ifneq ($(filter Network,$(LIK_MODULES)),)
LIK_MODULES += Core
endif
LIK_SELECTED := $(sort $(LIK_MODULES))
LIK_FILES := $(foreach m,$(LIK_SELECTED),$(LIK_ROOT)/src/LIK$(m).m)
LIK_CFLAGS := -I$(LIK_ROOT)/include -fobjc-arc
LIK_FRAMEWORKS := Foundation
ifneq ($(filter UI,$(LIK_SELECTED)),)
LIK_FRAMEWORKS += UIKit
endif
ifneq ($(filter Secrets,$(LIK_SELECTED)),)
LIK_FRAMEWORKS += Security
endif
