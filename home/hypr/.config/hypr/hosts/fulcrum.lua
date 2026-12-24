-- fulcrum: gaming desktop (AMD CPU, NVIDIA GPU).

-- Every connected monitor at its preferred mode, side by side. Name outputs
-- here (`hyprctl monitors`) to pin positions, refresh rates or scaling.
hl.monitor({
  output   = "",
  mode     = "highrr",
  position = "auto",
  scale    = "1",
})

-- NVIDIA: VA-API through nvidia-vaapi-driver, GLX from the NVIDIA libraries.
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
hl.env("NVD_BACKEND", "direct")
