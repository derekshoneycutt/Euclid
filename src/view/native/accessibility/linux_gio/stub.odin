#+build !linux
package linux_gio

// Worker is empty outside Linux; the owner retains only platform-native storage.
Worker :: struct {}
