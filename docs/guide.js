const windowControl = document.querySelector("#window");
const command = document.querySelector("#command");
windowControl.addEventListener("change", () => {
  command.textContent = "powershell.exe -NoProfile -File .\\WifiUsageChecker.ps1 -Mode Current -Minutes " + windowControl.value + " -Json";
});
