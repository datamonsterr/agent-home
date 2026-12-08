# Kaggle batch runs

If needed, sign in with `kaggle auth login`. Check the current GPU quota with `kaggle quota` before launching. Set `kernel_dir` to your source directory and create metadata for a new kernel with `kaggle kernels init -p "$kernel_dir"`.

In `kernel-metadata.json`, set `id` to `owner/slug`, `title`, `code_file`, `language` to `python`, and `kernel_type` to `script` or `notebook`. Set `is_private` and `enable_gpu` to `true`. Enable `enable_internet` if dependencies or model weights require downloads. Write metrics and exports to `/kaggle/working/` so Kaggle collects them.

After pushing, set `kernel` to the `owner/slug/version` of the submitted run so both commands use the same version. Set `artifact_dir` to a local output directory.

```sh
kaggle kernels status "$kernel"
kaggle kernels output "$kernel" -p "$artifact_dir"
```
