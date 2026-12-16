// Package app is the thin router: args in, exit code out.
package app

import (
	"os"

	"setupai-remote/internal/cli"
)

func Run(args []string) int {
	return cli.Run(args, os.Stdout, os.Stderr)
}
