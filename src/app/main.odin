package reagence

import "core:log"

import "../common"

main :: proc() {
	context = common.main_context
	log.infof("Reagence version %s", common.REAGENCE_VERSION)
	platform_main()
}
