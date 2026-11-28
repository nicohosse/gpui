use std::{
    cell::Cell,
    ffi::{c_uint, c_void},
};

use gpui::AccessibilityDisplay;
use gpui_util::ResultExt;
use windows::Win32::UI::{
    Accessibility::{HCF_HIGHCONTRASTON, HIGHCONTRASTW},
    WindowsAndMessaging::{
        SPI_GETCLIENTAREAANIMATION, SPI_GETHIGHCONTRAST, SPI_GETWHEELSCROLLCHARS,
        SPI_GETWHEELSCROLLLINES, SPI_SETCLIENTAREAANIMATION, SPI_SETHIGHCONTRAST,
        SPI_SETWHEELSCROLLCHARS, SPI_SETWHEELSCROLLLINES, SYSTEM_PARAMETERS_INFO_ACTION,
        SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS, SystemParametersInfoW,
    },
};
use windows::core::BOOL;

/// Windows settings pulled from SystemParametersInfo
/// https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-systemparametersinfow
#[derive(Default, Debug, Clone)]
pub(crate) struct WindowsSystemSettings {
    pub(crate) mouse_wheel_settings: MouseWheelSettings,
}

/// How far one wheel notch scrolls.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum WheelScrollAmount {
    /// One screen, for the "One screen at a time" setting.
    Page,
    /// A number of lines, or characters for horizontal scrolling.
    Units(u32),
}

impl WheelScrollAmount {
    fn from_system_parameter(value: u32) -> Self {
        /// Not exposed by the `windows` crate.
        const WHEEL_PAGESCROLL: u32 = u32::MAX;

        match value {
            WHEEL_PAGESCROLL => Self::Page,
            units => Self::Units(units),
        }
    }
}

impl Default for WheelScrollAmount {
    fn default() -> Self {
        Self::Units(0)
    }
}

#[derive(Default, Debug, Clone)]
pub(crate) struct MouseWheelSettings {
    /// SEE: SPI_GETWHEELSCROLLCHARS
    pub(crate) wheel_scroll_chars: Cell<WheelScrollAmount>,
    /// SEE: SPI_GETWHEELSCROLLLINES
    pub(crate) wheel_scroll_lines: Cell<WheelScrollAmount>,
}

impl WindowsSystemSettings {
    pub(crate) fn new() -> Self {
        let mut settings = Self::default();
        settings.init();
        settings
    }

    fn init(&mut self) {
        self.mouse_wheel_settings.update();
    }

    pub(crate) fn update(&self, wparam: usize) {
        match SYSTEM_PARAMETERS_INFO_ACTION(wparam as u32) {
            SPI_SETWHEELSCROLLLINES | SPI_SETWHEELSCROLLCHARS => self.update_mouse_wheel_settings(),
            _ => {}
        }
    }

    fn update_mouse_wheel_settings(&self) {
        self.mouse_wheel_settings.update();
    }
}

impl MouseWheelSettings {
    fn update(&self) {
        self.update_wheel_scroll_chars();
        self.update_wheel_scroll_lines();
    }

    fn update_wheel_scroll_chars(&self) {
        let mut value = c_uint::default();
        let result = unsafe {
            SystemParametersInfoW(
                SPI_GETWHEELSCROLLCHARS,
                0,
                Some((&mut value) as *mut c_uint as *mut c_void),
                SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS::default(),
            )
        };

        let value = WheelScrollAmount::from_system_parameter(value);
        if result.log_err() != None && self.wheel_scroll_chars.get() != value {
            self.wheel_scroll_chars.set(value);
        }
    }

    fn update_wheel_scroll_lines(&self) {
        let mut value = c_uint::default();
        let result = unsafe {
            SystemParametersInfoW(
                SPI_GETWHEELSCROLLLINES,
                0,
                Some((&mut value) as *mut c_uint as *mut c_void),
                SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS::default(),
            )
        };

        let value = WheelScrollAmount::from_system_parameter(value);
        if result.log_err() != None && self.wheel_scroll_lines.get() != value {
            self.wheel_scroll_lines.set(value);
        }
    }
}

/// Reads the system's accessibility preferences for what an app shows.
///
/// A setting that can't be read counts as off, so a failed read never takes
/// effects away from the user.
pub(crate) fn accessibility_display() -> AccessibilityDisplay {
    AccessibilityDisplay {
        reduce_motion: !client_area_animation_enabled(),
        reduce_transparency: !transparency_effects_enabled(),
        increase_contrast: high_contrast_enabled(),
    }
}

/// Whether a `WM_SETTINGCHANGE` can change [`accessibility_display`]: the
/// animation and high contrast parameters, or the personalization area that
/// holds the transparency effects switch.
pub(crate) fn changes_accessibility_display(action: usize, area: Option<&str>) -> bool {
    match SYSTEM_PARAMETERS_INFO_ACTION(action as u32) {
        SPI_SETCLIENTAREAANIMATION | SPI_SETHIGHCONTRAST => true,
        _ => action == 0 && area == Some("ImmersiveColorSet"),
    }
}

/// Settings > Accessibility > Visual effects > Animation effects.
fn client_area_animation_enabled() -> bool {
    let mut enabled = BOOL::default();
    // SAFETY: SPI_GETCLIENTAREAANIMATION writes one BOOL, which `enabled` is.
    let result = unsafe {
        SystemParametersInfoW(
            SPI_GETCLIENTAREAANIMATION,
            0,
            Some((&mut enabled) as *mut BOOL as *mut c_void),
            SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS::default(),
        )
    };
    result.log_err().is_none() || enabled.as_bool()
}

/// Settings > Accessibility > Contrast themes.
fn high_contrast_enabled() -> bool {
    let mut high_contrast = HIGHCONTRASTW {
        cbSize: size_of::<HIGHCONTRASTW>() as u32,
        ..Default::default()
    };
    // SAFETY: SPI_GETHIGHCONTRAST writes one HIGHCONTRASTW, whose size
    // `cbSize` holds.
    let result = unsafe {
        SystemParametersInfoW(
            SPI_GETHIGHCONTRAST,
            high_contrast.cbSize,
            Some((&mut high_contrast) as *mut HIGHCONTRASTW as *mut c_void),
            SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS::default(),
        )
    };
    result.log_err().is_some() && high_contrast.dwFlags.contains(HCF_HIGHCONTRASTON)
}

/// Settings > Accessibility > Visual effects > Transparency effects. Windows
/// keeps this switch only in the registry, and it is on when the value is
/// missing.
fn transparency_effects_enabled() -> bool {
    windows_registry::CURRENT_USER
        .open(r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize")
        .and_then(|key| key.get_u32("EnableTransparency"))
        .map_or(true, |value| value != 0)
}

#[cfg(test)]
mod tests {
    use super::WheelScrollAmount;

    #[test]
    fn page_scroll_parameter_is_not_a_unit_count() {
        for (value, expected) in [
            (0, WheelScrollAmount::Units(0)),
            (3, WheelScrollAmount::Units(3)),
            (u32::MAX, WheelScrollAmount::Page),
        ] {
            assert_eq!(WheelScrollAmount::from_system_parameter(value), expected);
        }
    }
}
