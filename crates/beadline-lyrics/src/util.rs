use crate::error::LyricError;
use chrono::Duration;

pub fn parse_timestamp(raw: &str) -> Result<Duration, LyricError> {
    let s = raw.trim();
    if s.is_empty() {
        return Err(LyricError::InvalidTimestamp {
            ts: s.to_string(),
            msg: "empty timestamp".into(),
        });
    }

    if s.starts_with('.') {
        let frac = &s[1..];
        let digits: i64 = frac.parse().map_err(|_| LyricError::InvalidTimestamp {
            ts: s.to_string(),
            msg: "invalid fractional seconds".into(),
        })?;
        let factor = 10_i64.pow(frac.len() as u32);
        let ms = digits * 1000 / factor;
        return Ok(Duration::milliseconds(ms));
    }

    if let Some(colon_pos) = s.find(':') {
        let mins_str = &s[..colon_pos];
        let secs_str = &s[colon_pos + 1..];

        let mins: i64 = mins_str.parse().map_err(|_| LyricError::InvalidTimestamp {
            ts: s.to_string(),
            msg: "invalid minutes".into(),
        })?;

        let (secs, millis) =
            parse_seconds_and_ms(secs_str).map_err(|msg| LyricError::InvalidTimestamp {
                ts: s.to_string(),
                msg,
            })?;

        let total = mins * 60 + secs;
        return Ok(Duration::milliseconds(total * 1000 + millis));
    }

    let (secs, millis) = parse_seconds_and_ms(s).map_err(|msg| LyricError::InvalidTimestamp {
        ts: s.to_string(),
        msg,
    })?;

    Ok(Duration::milliseconds(secs * 1000 + millis))
}

fn parse_seconds_and_ms(s: &str) -> Result<(i64, i64), String> {
    if let Some(dot_pos) = s.find('.') {
        let int_part = &s[..dot_pos];
        let frac_part = &s[dot_pos + 1..];

        let secs: i64 = int_part
            .parse()
            .map_err(|_| "invalid seconds".to_string())?;

        let ms = match frac_part.len() {
            1 => frac_part.parse::<i64>().ok().map(|n| n * 100),
            2 => frac_part.parse::<i64>().ok().map(|n| n * 10),
            3 => frac_part.parse::<i64>().ok(),
            _ => frac_part[..3].parse::<i64>().ok(),
        }
        .ok_or_else(|| "invalid fractional seconds".to_string())?;

        Ok((secs, ms))
    } else {
        let secs: i64 = s.parse().map_err(|_| "invalid seconds".to_string())?;
        Ok((secs, 0))
    }
}

pub fn parse_word_timing(raw: &str) -> Result<Duration, LyricError> {
    let inner = raw.trim_start_matches('<').trim_end_matches('>').trim();
    parse_timestamp(inner)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn partial_ms() {
        let d = parse_timestamp(".500").unwrap();
        assert_eq!(d, Duration::milliseconds(500));
    }

    #[test]
    fn whole_seconds() {
        let d = parse_timestamp("10").unwrap();
        assert_eq!(d, Duration::seconds(10));
    }

    #[test]
    fn minutes_seconds() {
        let d = parse_timestamp("2:10").unwrap();
        assert_eq!(d, Duration::milliseconds(130_000));
    }

    #[test]
    fn minutes_seconds_with_ms() {
        let d = parse_timestamp("2:10.5").unwrap();
        assert_eq!(d, Duration::milliseconds(130_500));
    }

    #[test]
    fn two_digit_ms() {
        let d = parse_timestamp("2:10.50").unwrap();
        assert_eq!(d, Duration::milliseconds(130_500));
    }

    #[test]
    fn seconds_with_ms() {
        let d = parse_timestamp("10.5").unwrap();
        assert_eq!(d, Duration::milliseconds(10500));
    }

    #[test]
    fn word_timing() {
        let d = parse_word_timing("<.14>").unwrap();
        assert_eq!(d, Duration::milliseconds(140));
    }
}
