// Entry point for cluster-img (Pure-Cluster Full Media Pipeline CLI).

import std.sysutil
import src.options
import src.interactive
import src.pipeline

fn main() -> int:
    if sys_argc() == 0:
        opt := run_interactive_wizard()
        if opt.err != "":
            println("Error: " + opt.err)
            return 1
        return run_pipeline(opt)

    opt := parse_options()
    if opt.show_help:
        print_usage()
        return 0
    if opt.show_version:
        println("cluster-img 1.0.0 (pure Cluster)")
        return 0
    if opt.err != "":
        println("Error: " + opt.err)
        println("Run 'cluster-img --help' for usage.")
        return 1
    if opt.input_path == "":
        println("Error: missing input file or directory.")
        println("Run 'cluster-img --help' for usage.")
        return 1
    return run_pipeline(opt)
