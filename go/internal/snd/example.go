package snd

import _ "embed"

// exampleScript は `fge snd example` が出す調え済みの台本。
//
//go:embed examples/sound.snd.star
var exampleScript string
