module fedi

import crypto.sha256
import json2
import os
import time

struct Account {
	server string
	token  string
	handle string
}

fn account(server string, token string) !Account {
	host := server.trim_space().trim_string_left('https://').trim_right('/').to_lower()
	if host == '' || host.bytes().any(!it.is_alnum() && it !in [`-`, `.`, `:`]) {
		return error('Enter a server name like mastodon.social')
	}
	if token == '' || token.bytes().any(it <= 32 || it >= 127) {
		return error('Enter an access token')
	}
	return Account{host, token, ''}
}

struct Author {
	acct          string
	display_name  string
	avatar_static string
}

struct Media {
	id          string
	preview_url string
	url         string
	description string
}

struct Choice {
	title       string
	votes_count int
}

struct Poll {
	options []Choice
}

struct Status {
	url               string
	id                string
	account           Author
	created_at        string
	content           string
	visibility        string
	spoiler_text      string
	sensitive         bool
	media_attachments []Media
	poll              Poll
	reblog            ?&Status
	favourited        bool
	reblogged         bool
	favourites_count  int
	reblogs_count     int
	replies_count     int
}

const sections = ['Home', 'Local', 'Federated', 'Favourites', 'Bookmarks']
const endpoints = ['/timelines/home', '/timelines/public?local=true', '/timelines/public', '/favourites',
	'/bookmarks']

fn config_path() string {
	return os.join_path(os.config_dir() or { os.home_dir() }, 'vtk-fedi', 'accounts.json')
}

fn (a Account) cache_dir() string {
	return os.join_path(os.cache_dir(), 'vtk-fedi', sha256.hexhash(a.handle))
}

fn (a Account) timeline_path(endpoint string) string {
	return os.join_path(a.cache_dir(), sha256.hexhash(endpoint))
}

fn (a Account) image_path(url string) string {
	return os.join_path(a.cache_dir(), 'media', sha256.hexhash(url))
}

fn temporary(dir string, data string) !string {
	os.mkdir_all(dir, mode: 0o700)!
	path, mut f := os.create_temp_file(dir)!
	defer { f.close() }
	f.write_string(data) or {
		os.rm(path) or {}
		return err
	}
	return path
}

fn save(path string, data string) ! {
	tmp := temporary(os.dir(path), data)!
	os.mv(tmp, path) or {
		os.rm(tmp) or {}
		return err
	}
}

struct ApiError {
	error string
}

// Keep credentials and draft text out of the process arguments. Never forward
// the account header to a media host or follow an API redirect.
fn request(url string, token string, body string, picture string) !string {
	if !url.starts_with('https://') { return error('Expected an HTTPS URL') }
	mut args := ['-q', '-s', '--globoff', '--proto', '=https', '--connect-timeout', '6', '--max-time',
		'45', '--max-filesize', '16777216', '-w', '%{http_code}']
	dir := os.dir(config_path())
	header := if token != '' { temporary(dir, 'Authorization: Bearer ${token}\n')! } else { '' }
	defer { if header != '' { os.rm(header) or {} } }
	if header != '' { args << ['-H', '@${header}'] }
	data := if body != '' { temporary(dir, body)! } else { '' }
	defer { if data != '' { os.rm(data) or {} } }
	if data != '' {
		args << ['-H', 'Content-Type: application/json', '--data-binary', '@${data}']
	} else if picture != '' {
		escaped := picture.replace('\\', '\\\\').replace('"', '\\"')
		args << ['-F', 'file=@"${escaped}"']
	} else if token == '' {
		args << ['--location', '--max-redirs', '3']
	}
	args << url
	mut p := os.new_process(os.find_abs_path_of_executable('curl')!)
	defer { p.close() }
	p.set_args(args)
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	p.wait()
	if p.code != 0 || out.len < 3 { return error('Network error (curl ${p.code})') }
	code := out[out.len - 3..].int()
	result := out[..out.len - 3]
	if code < 200 || code >= 300 {
		detail := json2.decode[ApiError](result) or { ApiError{} }
		return error('HTTP ${code} ${detail.error}')
	}
	return result
}

fn (a Account) api(path string, body string) !string {
	return request('https://${a.server}/api/v1${path}', a.token, body, '')!
}

fn (a Account) upload(path string) !string {
	raw := request('https://${a.server}/api/v2/media', a.token, '', path)!
	mut media := json2.decode[Media](raw)!
	if media.id == '' { return error('Missing media ID') }
	for _ in 0 .. 20 {
		if media.url != '' { return media.id }
		time.sleep(time.second)
		media = json2.decode[Media](a.api('/media/${media.id}', '')!)!
	}
	return error('Picture processing timed out')
}

struct Draft {
	status           string
	visibility       string
	in_reply_to_id   string   @[omitempty]
	quoted_status_id string   @[omitempty]
	media_ids        []string @[omitempty]
	poll             ?NewPoll @[omitempty]
}

struct NewPoll {
	options    []string
	expires_in int
}

struct Instance {
	api_versions map[string]int
}

fn (a Account) publish(d Draft, paths []string) ! {
	// Older servers can silently ignore quoted_status_id and publish only the comment.
	if d.quoted_status_id != '' {
		raw := request('https://${a.server}/api/v2/instance', a.token, '', '')!
		instance := json2.decode[Instance](raw)!
		if instance.api_versions['mastodon'] < 7 {
			return error('This server does not advertise native quotes')
		}
	}
	mut ids := []string{}
	for path in paths { ids << a.upload(path)! }
	body := json2.encode(Draft{ ...d, media_ids: ids })
	a.api('/statuses', body)!
}
