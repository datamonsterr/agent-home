---
name: gpu-cv-research
description: Run remote GPU jobs on Google Colab or Kaggle. Use for Colab GPU or CUDA requests, Kaggle GPU kernels, computer vision training, fine-tuning, heavy inference, and GPU benchmarks.
---

# GPU Compute for Computer Vision and AI

Honor the requested backend. Use Kaggle for self-contained batch jobs and Colab for interactive work or a specific accelerator allowed by project or machine guardrails. Check quota or Compute Units before launching.

For Kaggle, follow the [Kaggle setup, polling, and download steps](references/kaggle.md). Set `kernel_dir` to the prepared kernel directory, then launch the run.

```sh
kaggle kernels push -p "$kernel_dir" --accelerator NvidiaTeslaT4
```

For Colab, complete [auth and preflight](references/colab.md) from the project directory. Set `session` to a new name, or to an approved existing session and skip `new`. Set `remote_output` to the file to retrieve and `artifact_dir` to a dedicated local directory. Pull available outputs and release any runtime you started, including after a failed job.

```sh
colab new -s "$session" --gpu T4
colab install -s "$session" -r requirements.txt
colab exec -s "$session" -f train.py
colab download -s "$session" "$remote_output" "$artifact_dir/$(basename "$remote_output")"
colab stop -s "$session"
```

Run a cheap job through launch and download before a sweep. Match its run ID, commit, and input hashes to the downloaded evidence, then load the artifact in the intended inference runtime and run a pinned sample. Record the decision, metrics, and artifact hashes in `results.tsv`. Keep datasets and weights out of Git.

Ideas from poteto/pstack (MIT)
