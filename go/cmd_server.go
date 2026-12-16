package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"

	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

const serverUsage = "fge server build|run [--dir <デモまたはサーバーのフォルダ>]"

func init() {
	register("server", serverUsage, cmdServer)
}

func cmdServer(out, errOut *strings.Builder, args []string, _ bool) int {
	if len(args) == 0 || (args[0] != "build" && args[0] != "run") {
		fmt.Fprintln(errOut, serverUsage)
		if len(args) == 1 && (args[0] == "--help" || args[0] == "-h") {
			return 0
		}
		return 2
	}
	options := flag.NewFlagSet("server "+args[0], flag.ContinueOnError)
	options.SetOutput(errOut)
	dir := options.String("dir", ".", "デモまたはサーバーのフォルダ")
	if err := options.Parse(args[1:]); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}
	if options.NArg() != 0 {
		fmt.Fprintln(errOut, serverUsage)
		return 2
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()
	if err := serveProject(ctx, *dir, args[0] == "run"); err != nil {
		fmt.Fprintln(errOut, "fge server:", err)
		var exit *exec.ExitError
		if errors.As(err, &exit) && exit.ExitCode() > 0 {
			return exit.ExitCode()
		}
		return 1
	}
	return 0
}

func serveProject(ctx context.Context, path string, run bool) error {
	dir, err := filepath.Abs(path)
	if err != nil {
		return err
	}
	if fileExists(filepath.Join(dir, "server", "flix.toml")) {
		dir = filepath.Join(dir, "server")
	}
	if !fileExists(filepath.Join(dir, "flix.toml")) {
		return fmt.Errorf("%s に server/flix.toml または flix.toml がありません", dir)
	}
	engine, _ := status.FindEngineDir(dir, "mk/game.mk")
	if engine == "" {
		engine = repoRoot()
	}
	compiler := os.Getenv("FLIX_JAR")
	if compiler == "" {
		compiler = filepath.Join(engine, "bin", "flix.jar")
	}
	compiler, err = filepath.Abs(compiler)
	if err != nil {
		return err
	}
	if !fileExists(compiler) {
		return fmt.Errorf("Flixコンパイラがありません: %s（FLIX_JAR で指定できます）", compiler)
	}
	java, err := javacmd.Resolve(engine)
	if err != nil {
		return err
	}
	artifact, err := buildServerJar(ctx, dir, engine, java, compiler)
	if err != nil {
		return err
	}
	fmt.Fprintln(os.Stderr, "[fge server]", artifact)
	if !run {
		return nil
	}
	cmd := exec.CommandContext(ctx, java, "-XX:+UseZGC", "-Xms64m", "-Xmx256m", "-jar", artifact)
	cmd.Dir = dir
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	return cmd.Run()
}

func buildServerJar(ctx context.Context, dir, engine, java, compiler string) (string, error) {
	stage, cleanup, err := prepareServerProject(dir, engine)
	if err != nil {
		return "", err
	}
	defer cleanup()
	ram := os.Getenv("FGE_MAX_RAM_PERCENT")
	if ram == "" {
		ram = "50"
	}
	cmd := exec.CommandContext(ctx, java, "-Xss32m", "-XX:MaxRAMPercentage="+ram, "-XX:TieredStopAtLevel=1", "-Dstdout.encoding=UTF-8", "-Dstderr.encoding=UTF-8", "-jar", compiler, "build-jar")
	cmd.Dir = stage
	cmd.Stdout, cmd.Stderr = os.Stderr, os.Stderr
	if err := cmd.Run(); err != nil {
		return "", err
	}
	built := filepath.Join(stage, "artifact", filepath.Base(stage)+".jar")
	dest := filepath.Join(dir, "artifact")
	if err := os.MkdirAll(dest, 0755); err != nil {
		return "", err
	}
	temp, err := os.CreateTemp(dest, ".server-*.jar")
	if err != nil {
		return "", err
	}
	defer os.Remove(temp.Name())
	if err := temp.Close(); err != nil {
		return "", err
	}
	if err := copyFile(built, temp.Name()); err != nil {
		return "", err
	}
	path := filepath.Join(dest, "server.jar")
	return path, os.Rename(temp.Name(), path)
}
