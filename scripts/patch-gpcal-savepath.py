import sys; p=sys.argv[1]; s=open(p).read()
old='''        savepath = Path.home() / ".config" / "autostart"
        savepath.mkdir(parents=True,exist_ok=True)
        savepath = savepath / "GPcal.sh"
        self.ui_gamepad.calibration.save_configuration(savepath)
        savepath.chmod(0o777)'''
new='''        # AYN Thor Omarchy image: system-wide, applied at boot by thor-gpcal-apply.service
        savepath = Path("/etc/thor")
        savepath.mkdir(parents=True,exist_ok=True)
        savepath = savepath / "gpcal.sh"
        self.ui_gamepad.calibration.save_configuration(savepath)
        savepath.chmod(0o755)'''
if new in s: print("GPcal already patched"); sys.exit()
assert old in s, "GPcal save_calibration changed upstream"
open(p,'w').write(s.replace(old,new)); print("GPcal save path patched")
