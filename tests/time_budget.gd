extends RefCounted
## A machine-relative clock for the tests' timing tripwires (#593): a fixed,
## pure GDScript workload timed in the same run, so a tripwire reads "this code
## takes at most N references" and a faster or slower machine moves both
## sides alike. The specs' millisecond budgets stay measured on a quiet
## machine; this only catches a regression.

## The reference: building and summing a dictionary of REFERENCE_SIZE string
## keys, the kind of work the kernel's readers do. Its best of `runs`, in ms.
const REFERENCE_SIZE := 20000


static func reference_ms(runs := 5) -> float:
	var best := INF
	for r in runs:
		var t0 := Time.get_ticks_usec()
		var d := {}
		for i in REFERENCE_SIZE:
			d["k%d" % i] = i
		var sum := 0
		for k: String in d:
			sum += int(d[k])
		best = minf(best, float(Time.get_ticks_usec() - t0) / 1000.0)
		assert(sum == REFERENCE_SIZE * (REFERENCE_SIZE - 1) / 2)
	return best
