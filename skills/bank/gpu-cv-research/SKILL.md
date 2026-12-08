---
name: gpu-cv-research
description: Run remote GPU jobs on Google Colab or Kaggle. Use for Colab GPU or CUDA requests, Kaggle GPU kernels, computer vision training, fine-tuning, heavy inference, and GPU benchmarks.
---

# GPU Compute for Computer Vision and AI

Honor the requested backend. Use Kaggle for self-contained batch jobs and Colab for repo sync or a specific accelerator allowed by project or machine guardrails. Check quota or Compute Units before launching.

For Kaggle, follow the [Kaggle setup, polling, and download steps](references/kaggle.md). Set `kernel_dir` to the prepared kernel directory, then launch the run.

```sh
kaggle kernels push -p "$kernel_dir" --accelerator NvidiaTeslaT4
```

For Colab, complete [auth and preflight](references/colab.md) from the project directory. Run `up` if a runtime is needed and set `session` to the returned `name` or an approved existing session. Set `remote_output` to the file or directory to retrieve and `artifact_dir` to a dedicated local directory. Pull available outputs and release any runtime you started, including after a failed job.

```sh
orca-colab up --gpu auto --json
orca-colab sync --session "$session" --json
orca-colab job submit --session "$session" --name train --wait --json -- python3 train.py
orca-colab pull --session "$session" "$remote_output" "$artifact_dir" --json
orca-colab down --session "$session" --json
```

Run a cheap job through launch and download before a sweep. Match its run ID, commit, and input hashes to the downloaded evidence, then load the artifact in the intended inference runtime and run a pinned sample. Record the decision, metrics, and artifact hashes in `results.tsv`. Keep datasets and weights out of Git.

Ideas from poteto/pstack (MIT)
