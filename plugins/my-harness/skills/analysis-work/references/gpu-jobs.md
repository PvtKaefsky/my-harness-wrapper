# GPU jobs

An analysis thread that uses Claude Science writes a run that needs a GPU as a job. A test thread runs it in a Docker container with `scripts/gpu-job.sh` of the deployed harness copy.

## Before a job

- No job rests on a Human-owned decision of `my-harness:research-workflow` that is still open.
- The expected result and its tolerance are set before the run. The same seed can give other random numbers on another model of card, so a hash from one card is no expected result for another.
- The thread asks the user once for each job or named series. The question names the purpose, the computer, the time, the graphics memory, the download and the disk it takes. A message of the user that already names the job and the computer is the yes, except for a job that downloads an image or runs longer than ten minutes.
- The computer is the one the user named, then the first one online in the preferred order in project memory. Where neither is there, the thread asks. It says which preferred computer is offline. A computer the user named gets no other in its place.
- Before a series of model runs, the user gets the plan and the highest cost.
- For a job that needs a login or a token, the thread stops and asks the user.

## The job folder

`kb/active/<slug>/gpu-jobs/<job>/` holds the whole job. A changed script is a new job, and so is a repeat.

| File | Content |
| --- | --- |
| `job.md` | The goal with its hypothesis and experiment, `pilot` or `protocol run`, the computer, the graphics memory it needs in MiB, the expected result, and the files to return |
| `job.json` | The fields below |
| `Dockerfile`, the requirements, the scripts and small inputs | For a pilot. In a protocol run they are in the commit |
| `SHA256SUMS` | The output of `sha256sum` for every other file of the folder |

| Field of `job.json` | Value |
| --- | --- |
| `name` | The job's name, new in the repository's `runs/`: `a-z`, `0-9` and `-`, at most 63 characters, starting with a letter or a digit |
| `minutes`, `memory_gb` | The limits on time and main memory, whole numbers from 1. Docker sets no limit on graphics memory |
| `commit` | For a protocol run: the full hash of a pushed commit |
| `dockerfile`, `args`, `out` | Where they differ from `Dockerfile`, the image's `CMD` and `/out`. `args` is a list of strings |
| `inputs` | Folders on the computer that the user named, each as `{"path": ..., "at": ...}`, mounted read-only |

- The graphics memory in `job.md` is how much the card's used memory in `nvidia-smi` rises while the job runs, the CUDA context included, because PyTorch's own peak leaves the context out.
- No path in `job.json` holds a comma.
- The image holds everything the run needs, since the container has no network. Each image that the `Dockerfile` takes from outside, in `FROM`, `COPY --from=`, `RUN --mount=...,from=` or `# syntax=`, is written out with its tag and its digest. `scratch` and an earlier build stage named with `AS` need neither. Each Python package is named with its version and hash. A protocol run installs nothing with `apt`, which has no pin.
- `scripts/gpu-job.sh start` refuses a `Dockerfile` that holds `<<` in an instruction, a `# escape=` line, a NUL character, a quote or an escape character in a flag such as `--from=`, or, outside a comment, a control character other than a tab or a line end, or a character that is not ASCII, such as a no-break space. A longer script goes into a file that `COPY` brings in.
- In a protocol run, the image copies the whole repository with `.git`, because the run records its commit from there. A tracked file that `.dockerignore` drops marks the run as dirty. `out` is then the repository's `runs/` folder in the container.
- The code writes its results to `out`. Everything else it writes is lost with the container.

## Handing it over

The report asks the coordinator for the test thread and names the repository, the job folder, the hash of its `SHA256SUMS`, the computer, the time limit, the files to return, and whether the user approved a download. The ref of the marker is the job's commit, or the base branch for a pilot.

A test thread pauses when it is idle, while the container goes on as long as the computer and Docker stay on. For a job longer than a few minutes, the thread sets a reminder for the expected end and then asks for the records.

## After the run

- The records are in `runs/<job>/` of the repository's main checkout on that computer. They are never pushed. `git clean -x` there would delete them.
- The small files come back as project files whose names start with the job's name. The thread compares their hashes with those in the `SHA256SUMS` that `gpu-job.sh save` wrote and printed, which the test thread's report carries, copies the files to `gpu-jobs/<job>/returned/`, and calculates its tables and figures from these copies in its own cells. The report names the files at the top of the project files, which the thread leaves there.
- Larger files are read from the computer once the user allows access to the folder. Checkpoints stay there, and the report gives their path and hash.
- A value stands beside the name of its job. A number from a pilot is preliminary and does not enter `results.md`.
