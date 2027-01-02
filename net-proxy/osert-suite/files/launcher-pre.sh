# The start-up settings of upstream's run.sh

# Swing windows stay blank under these compositors without this hint
if [[ -z ${_JAVA_AWT_WM_NONREPARENTING+x} ]]; then
	case ":${XDG_CURRENT_DESKTOP,,}:" in
		*:sway:*|*:i3:*|*:hyprland:*|*:river:*|*:dwl:*|*:bspwm:*|*:labwc:*)
			export _JAVA_AWT_WM_NONREPARENTING=1 ;;
	esac
fi

export MALLOC_ARENA_MAX="${MALLOC_ARENA_MAX:-2}"

# Settings > Suite > Performance > Maximum memory usage, in megabytes
osert_memory="-XX:MaxRAMPercentage=50"
if [[ -r ${HOME}/.osertsuite/memory-mb ]]; then
	osert_mb="$(tr -cd '0-9' < "${HOME}/.osertsuite/memory-mb" | cut -c1-7)"
	[[ -n ${osert_mb} ]] && (( 10#${osert_mb} >= 256 )) && osert_memory="-Xmx${osert_mb}m"
fi

osert_scale=""
if [[ ${OSERTSUITE_SCALE} =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
	osert_scale="-Dsun.java2d.uiScale=${OSERTSUITE_SCALE} -Dosertsuite.scaled=${OSERTSUITE_SCALE}"
fi

gjl_java_args="${osert_memory} -XX:+UseG1GC -Xms64m -XX:MinHeapFreeRatio=10 -XX:MaxHeapFreeRatio=30
	-XX:G1PeriodicGCInterval=15000 -XX:+UseCompactObjectHeaders ${osert_scale}"
