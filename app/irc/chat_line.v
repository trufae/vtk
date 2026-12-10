module irc

struct ChatLine {
	text       string
	nick       string
	nick_start int
	nick_end   int
}

fn nick_line(before string, nick string, after string) ChatLine {
	name := log_text(nick)
	return ChatLine{
		text:       before + name + log_text(after)
		nick:       nick
		nick_start: before.len
		nick_end:   before.len + name.len
	}
}

fn nick_at(lines []ChatLine, offset int) ?string {
	mut start := 0
	for line in lines {
		if offset < start + line.text.len {
			within := offset - start
			return if within >= line.nick_start && within < line.nick_end {
				line.nick
			} else {
				none
			}
		}
		start += line.text.len + 1
	}
	return none
}
